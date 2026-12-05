-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E5 / Seção 6.1 - Consultas SQL (PostgreSQL 14 ou superior)
--
-- Executar depois de 01_esquema.sql e 02_carga.sql, com o psql:
--     psql -d <banco> -f 04_consultas.sql
-- O script só lê dados (nenhum INSERT, UPDATE ou DELETE).
--
-- Modelo de anotação (o mesmo do 03_verificacao.sql, adaptado a consultas):
--   Qnn | requisito da E5 | regra do domínio (RF/RN) | consulta da seção 4
--   Pergunta  : enunciado em linguagem natural;
--   Álgebra   : expressão equivalente da álgebra relacional;
--   Técnica   : recurso SQL usado e por quê;
--   Esperado  : número de linhas sobre a base da E4 (carga com semente
--               fixa). O sinal "~" marca contagem que depende da data de
--               execução, porque a carga gera datas relativas a
--               CURRENT_DATE; nesses casos o que vale é "pelo menos 1".
--   O \echo '== Qnn' separa as saídas no psql.
--
-- Cobertura dos requisitos mínimos da E5 (24 consultas; mínimo 12):
--   junção escrita de 4 formas ........ Q01 a Q04 (mesma pergunta):
--                                       FROM/WHERE, INNER JOIN ON,
--                                       NATURAL JOIN, INNER JOIN USING;
--                                       Q23 (semijunção com IN, forma extra)
--   operadores de junção (seção 6) .... inner: Q02, Q09, Q10, Q16, Q17
--                                       left : Q06, Q07
--                                       right: Q22
--   diferença ......................... Q05, Q11
--   divisão ........................... Q08
--   GROUP BY com HAVING ............... Q09, Q10
--   subconsulta correlacionada ........ Q11, Q12, Q13, Q14, Q15
--   filtro nas colunas de saida ....... Q10, Q18, Q21 (motivo), Q15 (id_lote),
--     (devolutiva da E4)                Q24 (motivo + data_hora)
--   todas retornam >= 1 linha sobre a base da E4 (conferido por execução)
--
-- Correspondência com as 12 consultas de álgebra da seção 4:
--   AR1=Q05  AR2=Q01..Q04,Q23  AR3=Q21  AR4=Q19  AR5=Q15  AR6=Q08
--   AR7=Q06  AR8=Q18  AR9=Q20  AR10=Q17  AR11=Q11  AR12=Q16
-- =====================================================================

\echo '#### Consultas da E5'

-- =====================================================================
-- 1. A MESMA JUNÇÃO ESCRITA DE QUATRO FORMAS (Q01 a Q04)
--    Pergunta comum (AR2): nomes dos produtos perecíveis medidos em Kg.
--    produto e unidade_medida só compartilham a coluna id_unidade.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q01 | Junção, forma 1/4 | RF01 | AR2
-- Pergunta: Quais os nomes dos produtos perecíveis medidos em Kg?
-- Álgebra : πnome(σperecivel ∧ sigla='Kg' ∧ p.id_unidade=u.id_unidade (Produto × UnidadeMedida))
-- Técnica : produto cartesiano + seleção (FROM a, b WHERE). Sem o
--           predicado de junção seriam 55 x 3 linhas.
-- Esperado: 14 linhas (as mesmas de Q02, Q03 e Q04).
-- ---------------------------------------------------------------------
\echo '== Q01'
SELECT p.nome
  FROM produto p, unidade_medida u
 WHERE p.id_unidade = u.id_unidade
   AND p.perecivel
   AND u.sigla = 'Kg'
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q02 | Junção, forma 2/4 | RF01 | AR2
-- Pergunta: idem Q01.
-- Álgebra : πnome(σperecivel(Produto) ⋈p.id_unidade=u.id_unidade σsigla='Kg'(UnidadeMedida))
-- Técnica : INNER JOIN ... ON. Forma preferida: a condição de junção
--           fica em ON e os filtros em WHERE.
-- Esperado: 14 linhas, as mesmas de Q01.
-- ---------------------------------------------------------------------
\echo '== Q02'
SELECT p.nome
  FROM produto p
 INNER JOIN unidade_medida u ON (u.id_unidade = p.id_unidade)
 WHERE p.perecivel
   AND u.sigla = 'Kg'
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q03 | Junção, forma 3/4 | RF01 | AR2
-- Pergunta: idem Q01.
-- Álgebra : πnome(σperecivel(Produto) ⋈ σsigla='Kg'(UnidadeMedida))  (junção natural)
-- Técnica : NATURAL JOIN: une pelas colunas de mesmo nome. Aqui só
--           id_unidade é comum, por isso é seguro. Com categoria seria
--           um erro: produto e categoria compartilham id_categoria e
--           nome, e a junção exigiria nomes iguais (resultado vazio).
--           Por essa fragilidade, não é usado nas demais consultas.
-- Esperado: 14 linhas, as mesmas de Q01.
-- ---------------------------------------------------------------------
\echo '== Q03'
SELECT nome
  FROM produto
NATURAL JOIN (SELECT id_unidade FROM unidade_medida WHERE sigla = 'Kg') AS kg
 WHERE perecivel
 ORDER BY nome;

-- ---------------------------------------------------------------------
-- Q04 | Junção, forma 4/4 | RF01 | AR2
-- Pergunta: idem Q01.
-- Álgebra : πnome(σperecivel(Produto) ⋈ σsigla='Kg'(UnidadeMedida))  (equijunção em id_unidade)
-- Técnica : INNER JOIN ... USING (id_unidade): a coluna de junção é
--           nomeada explicitamente e aparece uma só vez no resultado.
--           Diferente do NATURAL JOIN (Q03), não depende de quais outras
--           colunas têm o mesmo nome nas duas tabelas.
-- Esperado: 14 linhas, as mesmas de Q01.
-- ---------------------------------------------------------------------
\echo '== Q04'
SELECT p.nome
  FROM produto p
 INNER JOIN unidade_medida u USING (id_unidade)
 WHERE p.perecivel
   AND u.sigla = 'Kg'
 ORDER BY p.nome;

-- =====================================================================
-- 2. DIFERENÇA, JUNÇÕES EXTERNAS E DIVISÃO
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q05 | Diferença | RF02, RF09 | AR1
-- Pergunta: Quais produtos estão em falta (nenhum lote com saldo)?
-- Álgebra : πnome(Produto ⋈ (πid_produto(Produto) − πid_produto(σquantidade_atual>0(Lote))))
-- Técnica : EXCEPT, que elimina duplicatas como a diferença da álgebra.
--           Entram também produtos só de catálogo, sem nenhum lote.
-- Esperado: 2 linhas (Fermento biológico 10g, sem lote, e Leite
--           condensado 395g, cuja entrega cessou nos últimos 45 dias) ~
-- ---------------------------------------------------------------------
\echo '== Q05'
SELECT p.id_produto, p.nome
  FROM produto p
 WHERE p.id_produto IN (SELECT id_produto FROM produto
                        EXCEPT
                        SELECT id_produto FROM lote WHERE quantidade_atual > 0)
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q06 | Junção externa à esquerda | RF01, RF02 | AR7
-- Pergunta: Para todos os produtos do sistema, quantos lotes já tiveram
--           e qual o custo unitário médio (0 lotes e custo nulo se não houver)?
-- Álgebra : Produto ⟕p.id_produto=l.id_produto Lote, agregada por produto
-- Técnica : LEFT JOIN + GROUP BY. INNER JOIN perderia os produtos sem
--           lote. COUNT(l.id_lote) conta só lotes existentes (COUNT(*)
--           contaria 1 para o produto sem lote). A agregação evita
--           devolver as 3.594 linhas de lote da AR7 literal.
-- Esperado: 55 linhas (uma por produto); 1 com 0 lotes (Fermento).
-- ---------------------------------------------------------------------
\echo '== Q06'
SELECT p.id_produto, p.nome,
       COUNT(l.id_lote)               AS qtd_lotes,
       ROUND(AVG(l.custo_unitario),2) AS custo_medio
  FROM produto p
  LEFT JOIN lote l ON (l.id_produto = p.id_produto)
 GROUP BY p.id_produto, p.nome
 ORDER BY qtd_lotes, p.nome;

-- ---------------------------------------------------------------------
-- Q07 | Junção externa + IS NULL (anti-junção) | RF03
-- Pergunta: Quais fornecedores não têm nenhuma visita agendada?
-- Álgebra : πnome(σa.id_fornecedor IS NULL (Fornecedor ⟕ AgendaVisita))
-- Técnica : LEFT JOIN e teste IS NULL sobre a chave da tabela da direita
--           (parte da PK, que nunca é nula nas linhas casadas).
-- Esperado: 1 linha (Atacadão Central; são 7 fornecedores e 8 agendas).
-- ---------------------------------------------------------------------
\echo '== Q07'
SELECT f.id_fornecedor, f.nome, f.segmento
  FROM fornecedor f
  LEFT JOIN agenda_visita a ON (a.id_fornecedor = f.id_fornecedor)
 WHERE a.id_fornecedor IS NULL
 ORDER BY f.nome;

-- ---------------------------------------------------------------------
-- Q08 | Divisão | RF03, RN09 | AR6
-- Pergunta: Quais fornecedores estão autorizados a fornecer TODOS os
--           produtos perecíveis?
-- Álgebra : πnome(Fornecedor ⋈ (πid_fornecedor,id_produto(FornecedorProduto) ÷ πid_produto(σperecivel(Produto))))
-- Técnica : SQL não tem divisão; usa-se duplo NOT EXISTS ("não existe
--           perecível que o fornecedor não forneça"). O EXISTS inicial
--           evita verdade por vacuidade se não houvesse perecível.
-- Esperado: 1 linha (Atacadão Central, autorizado aos 25 perecíveis).
-- ---------------------------------------------------------------------
\echo '== Q08'
SELECT f.id_fornecedor, f.nome
  FROM fornecedor f
 WHERE EXISTS (SELECT 1 FROM produto WHERE perecivel)
   AND NOT EXISTS (
       SELECT 1
         FROM produto p
        WHERE p.perecivel
          AND NOT EXISTS (
              SELECT 1
                FROM fornecedor_produto fp
               WHERE fp.id_fornecedor = f.id_fornecedor
                 AND fp.id_produto    = p.id_produto))
 ORDER BY f.nome;

-- =====================================================================
-- 3. GROUP BY / HAVING
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q09 | GROUP BY + HAVING (soma condicional) | RN05, RN06, RF08
-- Pergunta: Quais clientes têm saldo devedor (débitos − pagamentos)
--           acima do limite de crédito?
-- Álgebra : γid_cliente; SUM(±valor)(MovimentoCaderneta) ⋈ Cliente, depois σsaldo > limite_credito
-- Técnica : SUM(CASE tipo ...) e HAVING comparando o agregado com uma
--           coluna do grupo (limite_credito, por isso no GROUP BY). A
--           RN06 só alerta e não bloqueia, então esse cenário existe.
-- Esperado: 22 linhas ~
-- ---------------------------------------------------------------------
\echo '== Q09'
SELECT c.id_pessoa, p.nome, c.limite_credito,
       SUM(CASE m.tipo WHEN 'DEBITO' THEN m.valor ELSE -m.valor END) AS saldo_devedor
  FROM cliente c
 INNER JOIN pessoa p              ON (p.id_pessoa = c.id_pessoa)
 INNER JOIN movimento_caderneta m ON (m.id_cliente = c.id_pessoa)
 GROUP BY c.id_pessoa, p.nome, c.limite_credito
HAVING SUM(CASE m.tipo WHEN 'DEBITO' THEN m.valor ELSE -m.valor END) > c.limite_credito
 ORDER BY saldo_devedor DESC;

-- ---------------------------------------------------------------------
-- Q10 | GROUP BY + HAVING (contagem), junção de 4 tabelas | RF04, RN08
-- Pergunta: Quais categorias tiveram mais de 100 saídas por DESCARTE
--           e quanto foi descartado?
-- Álgebra : γcategoria; COUNT(*), SUM(quantidade)(σmotivo='DESCARTE'(Saida) ⋈ Lote ⋈ Produto ⋈ Categoria), depois σqtd>100
-- Técnica : WHERE filtra as linhas antes de agrupar (motivo); HAVING
--           filtra os grupos depois (contagem).
-- Esperado: 6 linhas ~ (Legumes, Frutas, Pães e Bolos, Verduras, Leites
--           e Derivados, Queijos e Frios). As 6 somam 1.930 dos 2.059
--           descartes da tabela; os outros 129 são de não perecíveis
--           com validade vencida, em 8 categorias com menos de 100
--           descartes cada, que o HAVING elimina.
-- ---------------------------------------------------------------------
\echo '== Q10'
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

-- =====================================================================
-- 4. SUBCONSULTAS CORRELACIONADAS
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q11 | Diferença por NOT EXISTS (correlacionada) | RF06 | AR11
-- Pergunta: Quais pessoas cadastradas não são funcionárias?
-- Álgebra : πnome(Pessoa ⋈ (πid_pessoa(Pessoa) − πid_pessoa(Funcionario)))
-- Técnica : NOT EXISTS correlacionado com p.id_pessoa. Ana Clara é
--           funcionária e cliente (especialização compartilhada), logo
--           não aparece.
-- Esperado: 39 linhas (43 pessoas − 4 funcionários).
-- ---------------------------------------------------------------------
\echo '== Q11'
SELECT p.id_pessoa, p.nome
  FROM pessoa p
 WHERE NOT EXISTS (SELECT 1
                     FROM funcionario f
                    WHERE f.id_pessoa = p.id_pessoa)
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q12 | Correlacionada com agregação escalar (AVG) | RF02
-- Pergunta: Quais são os 10 lotes com maior custo unitário em relação
--           à média dos lotes do MESMO produto?
-- Álgebra : sem equivalente direto: exige agregação por grupo + junção
-- Técnica : a subconsulta depende de l1.id_produto e é reavaliada por
--           linha. O filtro > AVG devolve ~1.800 lotes; o ranking pela
--           razão custo/média e o LIMIT 10 deixam só os mais discrepantes.
-- Esperado: 10 linhas.
-- ---------------------------------------------------------------------
\echo '== Q12'
SELECT l1.id_lote, p.nome AS produto, l1.custo_unitario,
       (SELECT ROUND(AVG(l2.custo_unitario), 2)
          FROM lote l2
         WHERE l2.id_produto = l1.id_produto) AS custo_medio_produto,
       l1.data_registro
  FROM lote l1
 INNER JOIN produto p ON (p.id_produto = l1.id_produto)
 WHERE l1.custo_unitario > (SELECT AVG(l3.custo_unitario)
                              FROM lote l3
                             WHERE l3.id_produto = l1.id_produto)
 ORDER BY l1.custo_unitario / (SELECT AVG(l4.custo_unitario)
                                 FROM lote l4
                                WHERE l4.id_produto = l1.id_produto) DESC,
          l1.id_lote
 LIMIT 10;

-- ---------------------------------------------------------------------
-- Q13 | Correlacionada com SUM (lista de compras) | RF09
-- Pergunta: Quais produtos estão com saldo total abaixo do estoque
--           mínimo e quanto falta repor?
-- Álgebra : Produto ⋈ γid_produto; SUM(quantidade_atual)(Lote), depois σsaldo < estoque_minimo
-- Técnica : subconsulta escalar correlacionada; COALESCE trata o
--           produto sem lote (SUM nulo = saldo 0). Base da sugestão
--           automática de compras (a visão vw_lista_compras faz o
--           mesmo com GROUP BY).
-- Esperado: 3 linhas ~ (Leite condensado 395g, Detergente 500ml,
--           Fermento biológico 10g).
-- ---------------------------------------------------------------------
\echo '== Q13'
SELECT p.id_produto, p.nome, p.estoque_minimo,
       (SELECT COALESCE(SUM(l.quantidade_atual), 0)
          FROM lote l
         WHERE l.id_produto = p.id_produto) AS saldo_atual,
       p.estoque_minimo - (SELECT COALESCE(SUM(l.quantidade_atual), 0)
                             FROM lote l
                            WHERE l.id_produto = p.id_produto) AS a_repor
  FROM produto p
 WHERE p.estoque_minimo > (SELECT COALESCE(SUM(l.quantidade_atual), 0)
                             FROM lote l
                            WHERE l.id_produto = p.id_produto)
 ORDER BY a_repor DESC, p.nome;

-- ---------------------------------------------------------------------
-- Q14 | EXISTS correlacionado com duas condições | RN07, RN08
-- Pergunta: Quais produtos perecíveis têm lote vencido ainda com saldo
--           na prateleira?
-- Álgebra : πnome(Produto ⋈ σdata_validade<hoje ∧ quantidade_atual>0(Lote))
-- Técnica : EXISTS evita repetir o produto quando há vários lotes
--           vencidos. A carga baixa por DESCARTE só 85% do que sobra
--           dos lotes vencidos; o restante fica como saldo vencido.
-- Esperado: 25 linhas ~
-- ---------------------------------------------------------------------
\echo '== Q14'
SELECT p.id_produto, p.nome
  FROM produto p
 WHERE p.perecivel
   AND EXISTS (SELECT 1
                 FROM lote l
                WHERE l.id_produto = p.id_produto
                  AND l.data_validade < CURRENT_DATE
                  AND l.quantidade_atual > 0)
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q15 | EXISTS + NOT EXISTS correlacionados | RF02, RF04 | AR5
-- Pergunta: Quais produtos entraram em estoque (têm ao menos um lote)
--           mas nunca tiveram saída (estoque encalhado)?
-- Álgebra : πnome(Produto ⋈ (πid_produto(Lote) − πid_produto(Lote ⋈ Saida)))
-- Técnica : o EXISTS garante que produto só de catálogo (Fermento) não
--           seja tratado como encalhado; o NOT EXISTS testa a ausência
--           de qualquer saída em algum lote do produto.
-- Esperado: 1 linha (Molho de pimenta artesanal: um único lote, sem saída).
-- ---------------------------------------------------------------------
\echo '== Q15'
SELECT p.id_produto, p.nome
  FROM produto p
 WHERE EXISTS (SELECT 1
                 FROM lote l
                WHERE l.id_produto = p.id_produto)
   AND NOT EXISTS (SELECT 1
                     FROM lote l
                    INNER JOIN saida s ON (s.id_lote = l.id_lote)
                    WHERE l.id_produto = p.id_produto)
 ORDER BY p.nome;

-- =====================================================================
-- 5. DEMAIS CONSULTAS DA SEÇÃO 4 EM SQL
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q16 | Junção theta (desigualdade) | RF06, RN06 | AR12
-- Pergunta: Quais débitos têm, sozinhos, valor acima do limite de
--           crédito do cliente?
-- Álgebra : πid_movimento,data_hora,valor(σtipo='DEBITO'(MovimentoCaderneta) ⋈id_cliente=id_pessoa ∧ valor>limite_credito Cliente)
-- Técnica : a condição de junção mistura igualdade e ">" (theta-join).
-- Esperado: 12 linhas, entre elas o débito "Compra para festa de
--           aniversário" (185,40 contra limite de 100,00).
-- ---------------------------------------------------------------------
\echo '== Q16'
SELECT m.id_movimento, p.nome AS cliente, m.data_hora, m.valor,
       c.limite_credito, m.descricao
  FROM movimento_caderneta m
 INNER JOIN cliente c ON (m.id_cliente = c.id_pessoa AND m.valor > c.limite_credito)
 INNER JOIN pessoa p  ON (p.id_pessoa = c.id_pessoa)
 WHERE m.tipo = 'DEBITO'
 ORDER BY m.valor DESC, m.id_movimento;

-- ---------------------------------------------------------------------
-- Q17 | Autojunção | RF01 | AR10
-- Pergunta: Quais as subcategorias e a categoria-mãe de cada uma?
-- Álgebra : πnome,nome_pai(Categoria ⋈id_categoria_pai=id_pai CatPai)
-- Técnica : a mesma tabela com dois apelidos. Categorias raiz (pai
--           nulo) ficam de fora na junção interna.
-- Esperado: 14 linhas (21 categorias − 7 raízes).
-- ---------------------------------------------------------------------
\echo '== Q17'
SELECT sub.nome AS subcategoria, pai.nome AS categoria_mae
  FROM categoria sub
 INNER JOIN categoria pai ON (sub.id_categoria_pai = pai.id_categoria)
 ORDER BY pai.nome, sub.nome;

-- ---------------------------------------------------------------------
-- Q18 | Interseção | RF04, RN08 | AR8
-- Pergunta: Quais produtos tiveram saída por VENDA e também por DESCARTE?
-- Álgebra : πnome(Produto ⋈ (ProdVenda ∩ ProdDescarte))
-- Técnica : INTERSECT entre dois conjuntos de id_produto.
-- Esperado: 44 linhas ~
-- ---------------------------------------------------------------------
\echo '== Q18'
SELECT p.id_produto, p.nome
  FROM produto p
 WHERE p.id_produto IN (SELECT l.id_produto
                          FROM lote l
                         INNER JOIN saida s ON (s.id_lote = l.id_lote)
                         WHERE s.motivo = 'VENDA'
                        INTERSECT
                        SELECT l.id_produto
                          FROM lote l
                         INNER JOIN saida s ON (s.id_lote = l.id_lote)
                         WHERE s.motivo = 'DESCARTE')
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q19 | União | RF03, RF06 | AR4
-- Pergunta: Quais os nomes e telefones de todos os contatos
--           (fornecedores e pessoas)?
-- Álgebra : πnome,telefone(Fornecedor) ∪ πnome,telefone(Pessoa)
-- Técnica : UNION elimina duplicatas; UNION ALL as manteria.
-- Esperado: 50 linhas (7 fornecedores + 43 pessoas, sem repetição).
-- ---------------------------------------------------------------------
\echo '== Q19'
SELECT nome, telefone FROM fornecedor
UNION
SELECT nome, telefone FROM pessoa
 ORDER BY nome;

-- ---------------------------------------------------------------------
-- Q20 | Produto cartesiano explícito (CROSS JOIN) | RF05 | AR9
-- Pergunta: Na conferência nº 5, quais produtos tinham lotes já
--           vencidos na data da conferência?
-- Álgebra : πnome(Produto ⋈ σdata_validade<data_hora(Lote × πdata_hora(σid_conferencia=5(Conferencia))))
-- Técnica : CROSS JOIN entre a conferência escolhida (1 linha) e lote,
--           filtrado por data_validade < data da conferência. DISTINCT
--           elimina repetição de produtos com vários lotes vencidos.
-- Esperado: 24 linhas (a conferência nº 5 ocorreu 105 dias depois do
--           início do período da carga, então a contagem é fixa).
-- ---------------------------------------------------------------------
\echo '== Q20'
SELECT DISTINCT p.id_produto, p.nome
  FROM conferencia cf
 CROSS JOIN lote l
 INNER JOIN produto p ON (p.id_produto = l.id_produto)
 WHERE cf.id_conferencia = 5
   AND l.data_validade < cf.data_hora::date
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q21 | Junção encadeada de 3 tabelas com USING | RF04 | AR3
-- Pergunta: Quais os nomes dos produtos que já tiveram pelo menos uma
--           saída por venda?
-- Álgebra : πnome(Produto ⋈ (Lote ⋈ σmotivo='VENDA'(Saida)))
-- Técnica : USING (id_produto) e USING (id_lote) unem pelas colunas
--           nomeadas e as mostram uma vez só. DISTINCT elimina a
--           repetição por saída (a projeção da álgebra elimina; o
--           SELECT não).
-- Esperado: 53 linhas.
-- ---------------------------------------------------------------------
\echo '== Q21'
SELECT DISTINCT p.id_produto, p.nome
  FROM produto p
 INNER JOIN lote l  USING (id_produto)
 INNER JOIN saida s USING (id_lote)
 WHERE s.motivo = 'VENDA'
 ORDER BY p.nome;

-- =====================================================================
-- 6. CONSULTAS COMPLEMENTARES
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q22 | Junção externa à direita (RIGHT JOIN) | RF03
-- Pergunta: idem Q07 (fornecedores sem nenhuma visita agendada), com a
--           ordem das tabelas invertida.
-- Álgebra : πnome(σa.id_fornecedor IS NULL (AgendaVisita ⟖ Fornecedor))
-- Técnica : A RIGHT JOIN B preserva todas as linhas de B, a tabela da
--           direita; equivale a B LEFT JOIN A (Q07). O teste IS NULL
--           sobre a chave de agenda_visita deixa só os fornecedores sem
--           correspondente. O resultado tem de ser igual ao da Q07.
-- Esperado: 1 linha (Atacadão Central), a mesma de Q07.
-- ---------------------------------------------------------------------
\echo '== Q22'
SELECT f.id_fornecedor, f.nome, f.segmento
  FROM agenda_visita a
 RIGHT JOIN fornecedor f ON (f.id_fornecedor = a.id_fornecedor)
 WHERE a.id_fornecedor IS NULL
 ORDER BY f.nome;

-- ---------------------------------------------------------------------
-- Q23 | Semijunção com IN (forma extra da junção de Q01 a Q04) | RF01 | AR2
-- Pergunta: idem Q01.
-- Álgebra : πnome(σperecivel(Produto) ⋉ σsigla='Kg'(UnidadeMedida))  (semijunção)
-- Técnica : pertinência a conjunto (IN). Não é junção no sentido
--           estrito: nenhuma coluna de unidade_medida vai para o
--           resultado. Como só colunas de produto são projetadas, não
--           duplica linhas nem precisa de DISTINCT. Equivale a EXISTS.
-- Esperado: 14 linhas, as mesmas de Q01.
-- ---------------------------------------------------------------------
\echo '== Q23'
SELECT p.nome
  FROM produto p
 WHERE p.perecivel
   AND p.id_unidade IN (SELECT u.id_unidade
                          FROM unidade_medida u
                         WHERE u.sigla = 'Kg')
 ORDER BY p.nome;

-- ---------------------------------------------------------------------
-- Q24 | Filtro por período e motivo na tabela de grande volume | RF04, RN08
-- Pergunta: Quais produtos tiveram descarte nos últimos 30 dias, quantas
--           vezes e em que quantidade?
-- Álgebra : γnome; COUNT(*), SUM(quantidade)(σmotivo='DESCARTE' ∧ data_hora ≥ hoje−30(Saida) ⋈ Lote ⋈ Produto)
-- Técnica : as duas condições do WHERE caem sobre colunas de saida
--           (motivo e data_hora), candidatas aos índices da seção 8
--           (devolutiva da E4). DESCARTE é 0,9% das 233.884 saídas, por
--           isso o filtro é seletivo; o intervalo de datas restringe
--           ainda mais. Contraste: VENDA (Q18, Q21) é 77% da tabela e o
--           otimizador tende a manter o Seq Scan mesmo com índice.
-- Esperado: 35 linhas ~ (95 descartes no período: 23 produtos perecíveis
--           e 12 não perecíveis com validade vencida).
-- ---------------------------------------------------------------------
\echo '== Q24'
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
