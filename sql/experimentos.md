# Experimentos com índices (seção 8.2)

DCC060 – Trabalho Prático 2026.3 – Grupo 02

## 1. Como os experimentos foram feitos

- **Base:** a da E4 (`01_esquema.sql` + `02_carga.sql`), com a tabela `saida` de **233.884 linhas** (1.964 páginas de 8 kB, 15 MB).
- **SGBD:** PostgreSQL 16, configuração padrão (`seq_page_cost = 1`, `random_page_cost = 4`, `cpu_tuple_cost = 0,01`).
- **Índice testado:** `ix_saida_motivo_data`, B-tree em `saida (motivo, data_hora)`, criado pelo `07_indices.sql` (7,2 MB).
- **Consultas:** a Q10 e a Q24 da seção 6, como sugeriu a devolutiva da E5, e a Q21 como caso em que o índice não é usado.
- **Medição:** `EXPLAIN (ANALYZE, BUFFERS)`, 6 execuções de cada consulta em cada situação. A primeira foi descartada (aquecimento do cache) e o tempo registrado é a **mediana das outras 5**. Rodamos `ANALYZE saida` antes da série sem índice e logo depois do `CREATE INDEX`, para que o otimizador decidisse com estatísticas atualizadas.
- **Cache:** em todas as execuções os blocos vieram do cache (`shared hit`, nenhuma leitura de disco). Os tempos medem CPU e memória; com leitura de disco a diferença entre os planos seria maior.
- **Data das medições:** 04/12/2026. A Q24 depende de `CURRENT_DATE`: nessa data havia 79 descartes nos últimos 30 dias.

## 2. Resultados

| Consulta | Linhas na tabela | Tempo sem índice | Tempo com índice | Operação antes | Operação depois |
|---|---|---|---|---|---|
| Q10 – categorias com mais de 100 descartes | 233.884 | 12,46 ms | 3,84 ms | Parallel Seq Scan em `saida` | Bitmap Index Scan em `ix_saida_motivo_data` + Bitmap Heap Scan |
| Q24 – descartes dos últimos 30 dias | 233.884 | 13,05 ms | 1,07 ms | Parallel Seq Scan em `saida` | Index Scan usando `ix_saida_motivo_data` |
| Q21 – produtos com saída por VENDA (índice não usado) | 233.884 | 56,64 ms | 51,65 ms | Parallel Seq Scan em `saida` | Parallel Seq Scan em `saida` (sem mudança) |

| Consulta | Custo estimado sem índice | Custo estimado com índice | Blocos lidos sem índice | Blocos lidos com índice |
|---|---|---|---|---|
| Q10 | 4.857,49 | 2.287,01 (−53%) | 2.123 | 780 (−63%) |
| Q24 | 5.875,04 | 404,32 (−93%) | 2.150 | 105 (−95%) |
| Q21 | 5.943,26 | 5.946,95 (plano escolhido)<br>9.843,55 (índice forçado) | 2.120 | 2.120 (plano escolhido)<br>2.800 (índice forçado) |

Tempos de cada execução, em ms (as 5 consideradas):

| Consulta | Sem índice | Com índice |
|---|---|---|
| Q10 | 12,35 · 12,46 · 12,89 · 12,78 · 12,11 | 5,48 · 3,76 · 4,02 · 3,80 · 3,84 |
| Q24 | 14,55 · 11,99 · 13,05 · 11,33 · 13,06 | 1,07 · 1,08 · 1,10 · 1,05 · 1,06 |
| Q21 | 56,64 · 54,41 · 53,80 · 71,01 · 67,63 | 53,24 · 52,95 · 51,58 · 51,30 · 51,65 |
| Q21, índice forçado | – | 81,91 · 59,56 · 59,77 · 60,26 · 66,76 (mediana 60,26) |

## 3. Q10 – Seq Scan → Bitmap Index Scan

```sql
SELECT c.nome AS categoria, COUNT(*) AS qtd_descartes, SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l      ON (l.id_lote = s.id_lote)
 INNER JOIN produto p   ON (p.id_produto = l.id_produto)
 INNER JOIN categoria c ON (c.id_categoria = p.id_categoria)
 WHERE s.motivo = 'DESCARTE'
 GROUP BY c.nome
HAVING COUNT(*) > 100
 ORDER BY qtd_descartes DESC;
```

**Sem índice** (trecho do plano):

```
Sort  (cost=4857.47..4857.49 rows=7) (actual time=10.132..11.984 rows=6)
  ->  Finalize GroupAggregate  (cost=4854.43..4857.37 rows=7)
        ->  Gather Merge  ...  Workers Launched: 1
              ...
              ->  Hash Join  (cost=145.87..3832.92 rows=1266) (actual ... rows=1030 loops=2)
                    Hash Cond: (s.id_lote = l.id_lote)
                    ->  Parallel Seq Scan on saida s  (cost=0.00..3683.74 rows=1266) (actual time=0.030..6.715 rows=1030 loops=2)
                          Filter: ((motivo)::text = 'DESCARTE'::text)
                          Rows Removed by Filter: 115912
Execution Time: 12.109 ms
```

**Com índice:**

```
Sort  (cost=2286.99..2287.01 rows=7) (actual time=3.718..3.724 rows=6)
  ->  HashAggregate  (cost=2286.58..2286.90 rows=7)
        ...
        ->  Hash Join  (cost=193.63..2256.18 rows=1980) (actual ... rows=2059 loops=1)
              Hash Cond: (s.id_lote = l.id_lote)
              ->  Bitmap Heap Scan on saida s  (cost=47.77..2105.11 rows=1980) (actual time=0.225..1.446 rows=2059)
                    Recheck Cond: ((motivo)::text = 'DESCARTE'::text)
                    Heap Blocks: exact=702
                    ->  Bitmap Index Scan on ix_saida_motivo_data  (cost=0.00..47.27 rows=1980) (actual time=0.135..0.135 rows=2059)
                          Index Cond: ((motivo)::text = 'DESCARTE'::text)
Execution Time: 3.842 ms
```

**O que mudou no plano.** A leitura de `saida` deixou de ser um *Parallel Seq Scan*, que percorria as 233.884 linhas e descartava 231.825 pelo filtro (115.912 por processo), e passou a ser um *Bitmap Index Scan* seguido de *Bitmap Heap Scan*. O índice localiza as 2.059 linhas de DESCARTE e monta um mapa das páginas que as contêm (702 páginas, de 1.964). O *Bitmap Heap Scan* lê essas páginas em ordem física. O otimizador escolheu o bitmap, e não o *Index Scan* comum, porque 2.059 linhas espalhadas em 702 páginas resultariam em muitos acessos aleatórios repetidos à mesma página. Com o custo menor, o paralelismo (Gather Merge) também saiu do plano.

**Custo estimado × tempo real.** O custo caiu 53% (4.857 → 2.287) e o tempo caiu 69% (12,46 → 3,84 ms). Os dois andam na mesma direção, mas não na mesma proporção, porque o custo é uma unidade relativa do otimizador (1 = ler uma página sequencial), e não milissegundos. O modelo de custo supõe que as páginas podem vir do disco, e aqui todas estavam no cache. A estimativa de cardinalidade foi boa: 1.980 linhas previstas contra 2.059 reais (4% de erro), graças ao `ANALYZE`.

## 4. Q24 – Seq Scan → Index Scan

```sql
SELECT p.nome AS produto, COUNT(*) AS qtd_descartes, SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l    ON (l.id_lote = s.id_lote)
 INNER JOIN produto p ON (p.id_produto = l.id_produto)
 WHERE s.motivo = 'DESCARTE'
   AND s.data_hora >= CURRENT_DATE - 30
 GROUP BY p.nome
 ORDER BY qtd_descartes DESC, p.nome;
```

**Sem índice** (trecho):

```
Sort  (cost=5874.90..5875.04 rows=55) (actual time=10.935..12.953 rows=34)
  ...
        ->  Parallel Seq Scan on saida s  (cost=0.00..4715.58 rows=50) (actual time=7.579..7.881 rows=40 loops=2)
              Filter: (((motivo)::text = 'DESCARTE'::text) AND (data_hora >= (CURRENT_DATE - 30)))
              Rows Removed by Filter: 116902
Execution Time: 13.057 ms
```

**Com índice:**

```
Sort  (cost=404.19..404.32 rows=55) (actual time=0.985..0.989 rows=34)
  ->  GroupAggregate  (cost=401.13..402.60 rows=55)
        ...
        ->  Index Scan using ix_saida_motivo_data on saida s  (cost=0.42..250.15 rows=78) (actual time=0.032..0.071 rows=79)
              Index Cond: (((motivo)::text = 'DESCARTE'::text) AND (data_hora >= (CURRENT_DATE - 30)))
Execution Time: 1.059 ms
```

**O que mudou no plano.** O *Parallel Seq Scan*, que avaliava o filtro linha a linha e descartava 233.805 linhas, foi trocado por um *Index Scan*. As **duas** condições foram para o `Index Cond`. Como o índice está ordenado por `(motivo, data_hora)`, o PostgreSQL desce na árvore até a primeira entrada (`'DESCARTE'`, `CURRENT_DATE - 30`) e percorre as folhas até a última de DESCARTE: lê só as 79 entradas da faixa. Com tão poucas linhas, o *Index Scan* comum é mais barato que o bitmap. É por isso que a ordem das colunas importa: com `(data_hora, motivo)`, a faixa de datas traria todas as saídas dos últimos 30 dias, de todos os motivos.

**Custo estimado × tempo real.** Aqui a relação foi quase proporcional: o custo caiu 93% (5.875 → 404) e o tempo caiu 92% (13,05 → 1,07 ms). O número de blocos lidos caiu de 2.150 para 105. A estimativa foi de 78 linhas contra 79 reais. Quando a seletividade é alta (0,03% da tabela), o índice evita ler quase toda a tabela, e tanto o custo quanto o tempo refletem isso.

## 5. Q21 – o índice existe e não é usado

```sql
SELECT DISTINCT p.id_produto, p.nome
  FROM produto p
 INNER JOIN lote l  USING (id_produto)
 INNER JOIN saida s USING (id_lote)
 WHERE s.motivo = 'VENDA'
 ORDER BY p.nome;
```

**Com o índice criado** (plano escolhido pelo otimizador):

```
Unique  (cost=5946.54..5946.95 rows=55) (actual time=49.611..51.513 rows=53)
  ...
        ->  Parallel Seq Scan on saida s  (cost=0.00..3683.74 rows=105885) (actual time=0.003..10.824 rows=90286 loops=2)
              Filter: ((motivo)::text = 'VENDA'::text)
Execution Time: 51.647 ms
```

**Forçando o índice** (`SET LOCAL enable_seqscan = off`, só para a análise):

```
Unique  (cost=9843.13..9843.55 rows=55) (actual time=58.231..60.141 rows=53)
  ...
        ->  Parallel Bitmap Heap Scan on saida s  (cost=4167.46..7455.02 rows=105885) (actual time=4.721..14.757 rows=90286 loops=2)
              ->  Bitmap Index Scan on ix_saida_motivo_data  (cost=0.00..4122.46 rows=180005) (actual time=5.920..5.921 rows=180571)
                    Index Cond: ((motivo)::text = 'VENDA'::text)
Execution Time: 60.257 ms
```

**Por que o índice não é usado.** O filtro `motivo = 'VENDA'` tem seletividade baixa: são 180.571 das 233.884 saídas (77%). Pelas estatísticas do `ANALYZE` (`pg_stats.most_common_vals` de `motivo`), o otimizador sabe que vai precisar de praticamente todas as páginas da tabela. Usar o índice significaria ler as páginas do índice (7,2 MB) e, depois, quase todas as 1.964 páginas da tabela. A leitura sequencial lê só as páginas da tabela, em ordem, e pode dividir o trabalho entre processos. Por isso o custo estimado do plano com índice (9.843) é bem maior que o do Seq Scan (5.947).

A execução forçada confirma a escolha: o plano com índice leu 2.800 blocos contra 2.120 e levou 60,26 ms contra 51,65 ms (17% mais lento). A regra prática é que um índice B-tree só compensa quando o filtro seleciona uma fração pequena da tabela. O mesmo índice que acelerou a Q10 (DESCARTE, 0,9% das linhas) e a Q24 (0,03%) não serve para VENDA.

## 6. Conclusões

1. **Um índice composto atende duas consultas.** Com a igualdade (`motivo`) na frente e o intervalo (`data_hora`) atrás, a Q24 usa as duas colunas e a Q10 usa o prefixo.
2. **O ganho depende da seletividade, e não só da existência do índice.** 0,03% das linhas: 12× mais rápido. 0,9%: 3×. 77%: o índice é ignorado, e forçá-lo piora.
3. **O custo estimado acompanha a ordem dos planos, não os milissegundos.** Ele é uma unidade relativa, calibrada para um cenário com leitura de disco. Aqui tudo estava em cache, e mesmo assim o otimizador escolheu o plano mais rápido nas três consultas.
4. **Estatísticas atualizadas são o que permite essa escolha.** Depois do `ANALYZE`, as estimativas de linhas ficaram a menos de 5% do real nas três consultas.
5. **O índice tem custo.** Ocupa 7,2 MB (metade do tamanho da tabela) e precisa ser atualizado a cada INSERT em `saida`, a operação mais frequente do sistema. Para uma mercearia, esse custo de escrita é pequeno diante do ganho nas consultas de descarte.
