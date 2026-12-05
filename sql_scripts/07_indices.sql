-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E6 / Seção 8.1 - Índices secundários (PostgreSQL 14 ou superior)
--
-- Executar depois de 01 a 06, com o psql:
--     psql -d <banco> -f 07_indices.sql
-- O script é reexecutável e reproduz o experimento da seção 8.2:
--   1. remove o índice (se existir) e atualiza as estatísticas;
--   2. roda EXPLAIN ANALYZE das consultas sem o índice;
--   3. cria o índice e atualiza as estatísticas de novo;
--   4. roda as mesmas consultas com o índice.
-- As medições e a análise estão em experimentos.md.
--
-- Índice criado:
--   nome   : ix_saida_motivo_data
--   tabela : saida (233.884 linhas, a tabela de grande volume da seção 5.2)
--   colunas: (motivo, data_hora), nessa ordem
--   tipo   : B-tree (o padrão do PostgreSQL; serve a igualdade e a
--            intervalo, como data_hora >= ...)
--   para   : Q10 (filtra motivo = 'DESCARTE') e Q24 (filtra motivo =
--            'DESCARTE' e data_hora >= CURRENT_DATE - 30), como sugeriu
--            a devolutiva da E5.
--   Por que essa ordem: a igualdade (motivo) vem primeiro e o intervalo
--   (data_hora) depois. Assim a Q24 usa as duas colunas para delimitar a
--   faixa do índice, e a Q10, que só filtra motivo, usa o prefixo. Com
--   (data_hora, motivo), a Q10 não teria por onde começar.
--   Onde ele NÃO ajuda: Q21 (motivo = 'VENDA'). VENDA é 77% da tabela;
--   o otimizador estima que ler o índice e depois quase todas as páginas
--   da tabela custa mais que a leitura sequencial, e mantém o Seq Scan.
--
-- Por que ANALYZE depois do CREATE INDEX: o otimizador escolhe o plano
-- pelas estatísticas (pg_class, pg_statistic). O índice novo só entra
-- na conta com estimativas corretas de tamanho e seletividade.
-- =====================================================================

\set ON_ERROR_STOP off
\set VERBOSITY default

-- =====================================================================
-- 1. SEM ÍNDICE
-- =====================================================================
DROP INDEX IF EXISTS ix_saida_motivo_data;
ANALYZE saida;

\echo '== E01 | Q10 sem índice (esperado: Parallel Seq Scan on saida)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.nome AS categoria, COUNT(*) AS qtd_descartes,
       SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l      ON (l.id_lote = s.id_lote)
 INNER JOIN produto p   ON (p.id_produto = l.id_produto)
 INNER JOIN categoria c ON (c.id_categoria = p.id_categoria)
 WHERE s.motivo = 'DESCARTE'
 GROUP BY c.nome
HAVING COUNT(*) > 100
 ORDER BY qtd_descartes DESC;

\echo '== E02 | Q24 sem índice (esperado: Parallel Seq Scan on saida)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.nome AS produto,
       COUNT(*)          AS qtd_descartes,
       SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l    ON (l.id_lote = s.id_lote)
 INNER JOIN produto p ON (p.id_produto = l.id_produto)
 WHERE s.motivo = 'DESCARTE'
   AND s.data_hora >= CURRENT_DATE - 30
 GROUP BY p.nome
 ORDER BY qtd_descartes DESC, p.nome;

\echo '== E03 | Q21 sem índice (esperado: Parallel Seq Scan on saida)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT p.id_produto, p.nome
  FROM produto p
 INNER JOIN lote l  USING (id_produto)
 INNER JOIN saida s USING (id_lote)
 WHERE s.motivo = 'VENDA'
 ORDER BY p.nome;

-- =====================================================================
-- 2. CRIAÇÃO DO ÍNDICE
-- =====================================================================
CREATE INDEX ix_saida_motivo_data ON saida (motivo, data_hora);
ANALYZE saida;

-- ---------------------------------------------------------------------
-- E04 | Catálogo: índices de saida
-- Esperado: pk_saida e ix_saida_motivo_data (B-tree).
-- ---------------------------------------------------------------------
\echo '== E04'
SELECT indexname, indexdef,
       pg_size_pretty(pg_relation_size(indexname::regclass)) AS tamanho
  FROM pg_indexes
 WHERE tablename = 'saida'
 ORDER BY indexname;

-- =====================================================================
-- 3. COM ÍNDICE
-- =====================================================================
\echo '== E05 | Q10 com índice (esperado: Bitmap Index Scan + Bitmap Heap Scan)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.nome AS categoria, COUNT(*) AS qtd_descartes,
       SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l      ON (l.id_lote = s.id_lote)
 INNER JOIN produto p   ON (p.id_produto = l.id_produto)
 INNER JOIN categoria c ON (c.id_categoria = p.id_categoria)
 WHERE s.motivo = 'DESCARTE'
 GROUP BY c.nome
HAVING COUNT(*) > 100
 ORDER BY qtd_descartes DESC;

\echo '== E06 | Q24 com índice (esperado: Index Scan using ix_saida_motivo_data)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.nome AS produto,
       COUNT(*)          AS qtd_descartes,
       SUM(s.quantidade) AS total_descartado
  FROM saida s
 INNER JOIN lote l    ON (l.id_lote = s.id_lote)
 INNER JOIN produto p ON (p.id_produto = l.id_produto)
 WHERE s.motivo = 'DESCARTE'
   AND s.data_hora >= CURRENT_DATE - 30
 GROUP BY p.nome
 ORDER BY qtd_descartes DESC, p.nome;

\echo '== E07 | Q21 com índice (esperado: continua Parallel Seq Scan; o índice não é usado)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT p.id_produto, p.nome
  FROM produto p
 INNER JOIN lote l  USING (id_produto)
 INNER JOIN saida s USING (id_lote)
 WHERE s.motivo = 'VENDA'
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- E08 | Q21 forçando o índice (só para a análise)
-- enable_seqscan = off faz o otimizador evitar a leitura sequencial.
-- Esperado: Bitmap Index Scan em ix_saida_motivo_data, com custo
-- estimado e tempo real maiores que os do Seq Scan de E07. Mostra que a
-- escolha do otimizador estava certa. O SET vale só dentro da transação.
-- ---------------------------------------------------------------------
\echo '== E08 | Q21 com o índice forçado'
BEGIN;
SET LOCAL enable_seqscan = off;
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT p.id_produto, p.nome
  FROM produto p
 INNER JOIN lote l  USING (id_produto)
 INNER JOIN saida s USING (id_lote)
 WHERE s.motivo = 'VENDA'
 ORDER BY p.nome;
ROLLBACK;

\echo '== FIM'
