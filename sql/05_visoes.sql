-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E5 / Seção 6.2 - Visões (PostgreSQL 14 ou superior)
--
-- Executar depois de 01_esquema.sql e 02_carga.sql, com o psql:
--     psql -d <banco> -f 05_visoes.sql
-- O script é reexecutável (CREATE OR REPLACE VIEW) e não altera dados: as
-- demonstrações do final usam BEGIN ... ROLLBACK ou são barradas. Única
-- marca: o INSERT barrado de W06 consome um valor da sequência de
-- produto.id_produto (sequências não voltam com ROLLBACK).
--
-- Cada visão traz, em comentário:
--   * ATOR: quem acessa (cargo de funcionario.cargo: DONA ou ATENDENTE);
--   * JUSTIFICATIVA: por que a visão existe (RF/RN atendido);
--   * ATUALIZÁVEL?: SIM ou NÃO, com a análise;
--   * RETORNO na carga da E4.
--
-- Critério de atualizabilidade (aula de Visões): o PostgreSQL aceita
-- INSERT/UPDATE/DELETE direto na visão quando ela tem uma só relação no
-- FROM, sem agregação, GROUP BY, HAVING, DISTINCT, LIMIT, OFFSET, WITH,
-- UNION/INTERSECT/EXCEPT, sem ser MATERIALIZED, e as colunas alteradas
-- mapeiam direto para colunas da tabela base.
--
-- Resumo:
--   visão                        ator               atualizável?
--   vw_lista_compras             DONA               NÃO
--   vw_saldo_caderneta           ATENDENTE e DONA   NÃO
--   vw_clientes_ativos           ATENDENTE e DONA   SIM
--   vw_pereciveis                DONA               SIM (com CHECK OPTION)
--
-- Privilégios: os atores viram as roles r_dona e r_atendente. Criar role
-- exige o privilégio CREATEROLE; sem ele, o script não falha: avisa com
-- NOTICE, cria as visões e pula os GRANT. Uma visão executa com os
-- privilégios do dono dela, então a role só precisa de acesso à visão,
-- não às tabelas base.
-- =====================================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'r_dona')      THEN CREATE ROLE r_dona;      END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'r_atendente') THEN CREATE ROLE r_atendente; END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'Sem privilégio para criar roles: as visões serão criadas, mas os GRANT serão pulados.';
END $$;

-- =====================================================================
-- V1 | vw_lista_compras
-- ATOR          : DONA (r_dona), que decide e faz os pedidos.
-- JUSTIFICATIVA : RF09. Lista só os produtos abaixo do estoque mínimo,
--   com o saldo atual (soma dos lotes) e a quantidade a repor. A dona
--   vê a lista pronta, sem acesso a custos de lote, caderneta ou dados
--   de funcionários.
-- ATUALIZÁVEL?  : NÃO.
-- ANÁLISE       : quatro relações no FROM, SUM, GROUP BY e HAVING. Cada
--   linha resume vários lotes, então um UPDATE em saldo_atual não tem
--   tupla base para onde ir. Só SELECT é concedido.
-- RETORNO       : 3 linhas (Leite condensado, Detergente, Fermento) ~
-- =====================================================================
CREATE OR REPLACE VIEW vw_lista_compras AS
SELECT p.id_produto,
       p.nome                                              AS produto,
       cat.nome                                            AS categoria,
       u.sigla                                             AS unidade,
       p.perecivel,
       p.estoque_minimo,
       COALESCE(SUM(l.quantidade_atual), 0)                AS saldo_atual,
       p.estoque_minimo - COALESCE(SUM(l.quantidade_atual), 0) AS a_repor
  FROM produto p
 INNER JOIN categoria cat    ON (cat.id_categoria = p.id_categoria)
 INNER JOIN unidade_medida u ON (u.id_unidade = p.id_unidade)
  LEFT JOIN lote l           ON (l.id_produto = p.id_produto)
 GROUP BY p.id_produto, p.nome, cat.nome, u.sigla, p.perecivel, p.estoque_minimo
HAVING COALESCE(SUM(l.quantidade_atual), 0) < p.estoque_minimo;

-- =====================================================================
-- V2 | vw_saldo_caderneta
-- ATOR          : ATENDENTE (r_atendente), no balcão, e DONA (r_dona).
-- JUSTIFICATIVA : RF06, RF08, RN05, RN06. Consolida por cliente o total
--   de débitos, o total de pagamentos, o saldo devedor e se ele passou
--   do limite (alerta visual da RN06). Evita que cada tela refaça a
--   mesma junção e agregação e calcule o saldo de modo diferente.
--   Expõe só nome, telefone e valores; não expõe CPF, endereço nem o
--   funcionário que lançou cada movimento.
-- ATUALIZÁVEL?  : NÃO.
-- ANÁLISE       : junta cliente, pessoa e movimento_caderneta, usa SUM
--   e GROUP BY, e tem colunas derivadas (totais, saldo, acima_do_limite)
--   sem mapeamento 1:1 com uma tupla. O ajuste do saldo é feito por
--   lançamento de débito ou pagamento, nunca na visão.
-- RETORNO       : 40 linhas (uma por cliente, inclusive sem movimento).
-- =====================================================================
CREATE OR REPLACE VIEW vw_saldo_caderneta AS
SELECT c.id_pessoa                                    AS id_cliente,
       p.nome                                         AS cliente,
       p.telefone,
       c.ativo,
       c.limite_credito,
       COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'DEBITO'),    0) AS total_debitos,
       COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'PAGAMENTO'), 0) AS total_pagamentos,
       COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'DEBITO'),    0)
     - COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'PAGAMENTO'), 0) AS saldo_devedor,
       COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'DEBITO'),    0)
     - COALESCE(SUM(m.valor) FILTER (WHERE m.tipo = 'PAGAMENTO'), 0) > c.limite_credito
                                                      AS acima_do_limite
  FROM cliente c
 INNER JOIN pessoa p ON (p.id_pessoa = c.id_pessoa)
  LEFT JOIN movimento_caderneta m ON (m.id_cliente = c.id_pessoa)
 GROUP BY c.id_pessoa, p.nome, p.telefone, c.ativo, c.limite_credito;

-- =====================================================================
-- V3 | vw_clientes_ativos
-- ATOR          : ATENDENTE (r_atendente) e DONA (r_dona).
-- JUSTIFICATIVA : RF06. O atendente mantém só os clientes ativos
--   (corrigir endereço, inativar um cadastro) sem misturar registros
--   desativados. O privilégio de UPDATE é por coluna: o atendente altera
--   endereco e ativo; só a dona altera limite_credito (RN06).
-- ATUALIZÁVEL?  : SIM (automaticamente).
-- ANÁLISE       : uma só relação (cliente), sem agregação, DISTINCT,
--   GROUP BY ou conjuntos; não é materializada; todas as colunas são
--   colunas simples da tabela base. A visão projeta todas as colunas
--   NOT NULL de cliente, então até INSERT seria possível (exige pessoa
--   já cadastrada), mas só UPDATE é concedido.
--   SEM WITH CHECK OPTION, de propósito: inativar (ativo = false) é a
--   operação de negócio desta visão, e a linha sair da visão depois do
--   UPDATE é o comportamento esperado. Com CHECK OPTION, essa operação
--   seria barrada. As restrições da tabela (ck_cliente_limite) valem.
-- RETORNO       : 38 linhas (40 clientes, 2 inativos na carga).
-- =====================================================================
CREATE OR REPLACE VIEW vw_clientes_ativos AS
SELECT id_pessoa, limite_credito, data_cadastro, endereco, ativo
  FROM cliente
 WHERE ativo;

-- =====================================================================
-- V4 | vw_pereciveis
-- ATOR          : DONA (r_dona), que ajusta o estoque mínimo do
--   hortifruti conforme a sazonalidade.
-- JUSTIFICATIVA : RF01, RF09. Restringe a alteração corriqueira a
--   produtos perecíveis e à coluna estoque_minimo. Nome, categoria,
--   unidade e código de barras ficam protegidos de alteração acidental.
-- ATUALIZÁVEL?  : SIM (automaticamente).
-- ANÁLISE       : uma só relação (produto), sem agregação nem conjuntos.
--   WITH CHECK OPTION impede um UPDATE que tire a linha da visão
--   (perecivel = false) e um INSERT de produto não perecível. O
--   privilégio UPDATE vai só na coluna estoque_minimo. INSERT pela
--   visão falha, porque id_categoria e id_unidade são NOT NULL sem
--   default e não estão na visão: produtos novos entram pela tabela.
--   DELETE não é concedido. ck_produto_estoque_minimo continua valendo.
-- RETORNO       : 25 linhas (um por produto perecível).
-- =====================================================================
CREATE OR REPLACE VIEW vw_pereciveis AS
SELECT id_produto, nome, perecivel, estoque_minimo
  FROM produto
 WHERE perecivel
  WITH CHECK OPTION;

-- =====================================================================
-- PRIVILÉGIOS (DCL): aplicados só se as duas roles existirem
-- =====================================================================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'r_dona')
     AND EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'r_atendente') THEN
    GRANT SELECT ON vw_lista_compras, vw_saldo_caderneta TO r_dona;
    GRANT SELECT ON vw_saldo_caderneta TO r_atendente;
    GRANT SELECT ON vw_clientes_ativos TO r_dona, r_atendente;
    GRANT UPDATE (endereco, ativo)                  ON vw_clientes_ativos TO r_atendente;
    GRANT UPDATE (limite_credito, endereco, ativo)  ON vw_clientes_ativos TO r_dona;
    GRANT SELECT ON vw_pereciveis TO r_dona;
    GRANT UPDATE (estoque_minimo) ON vw_pereciveis TO r_dona;
  ELSE
    RAISE NOTICE 'Roles r_dona/r_atendente ausentes: GRANT não aplicados.';
  END IF;
END $$;

-- =====================================================================
-- VERIFICAÇÃO (mesmo estilo do 03_verificacao.sql)
-- Os trechos com BEGIN ... ROLLBACK não alteram a base.
-- =====================================================================
\set VERBOSITY default

-- ---------------------------------------------------------------------
-- W01 | Catálogo confirma a análise de atualizabilidade
-- Esperado: vw_clientes_ativos YES/YES, vw_pereciveis YES/YES,
--           vw_lista_compras NO/NO, vw_saldo_caderneta NO/NO.
-- ---------------------------------------------------------------------
\echo '== W01'
SELECT table_name, is_updatable, is_insertable_into
  FROM information_schema.views
 WHERE table_schema = current_schema()
   AND table_name IN ('vw_lista_compras', 'vw_saldo_caderneta',
                      'vw_clientes_ativos', 'vw_pereciveis')
 ORDER BY table_name;

-- ---------------------------------------------------------------------
-- W02 | Todas as visões retornam linhas na base da E4
-- Esperado: 3 / 40 / 38 / 25 linhas, nessa ordem (a primeira contagem
--           depende da data de execução: ~).
-- ---------------------------------------------------------------------
\echo '== W02'
SELECT 'vw_lista_compras' AS visao, COUNT(*) AS linhas FROM vw_lista_compras
UNION ALL SELECT 'vw_saldo_caderneta', COUNT(*) FROM vw_saldo_caderneta
UNION ALL SELECT 'vw_clientes_ativos', COUNT(*) FROM vw_clientes_ativos
UNION ALL SELECT 'vw_pereciveis',      COUNT(*) FROM vw_pereciveis;

-- ---------------------------------------------------------------------
-- W03 | UPDATE aceito pela visão atualizável (vw_clientes_ativos)
-- Esperado: UPDATE 1; o endereço muda na tabela cliente; ROLLBACK desfaz.
-- ---------------------------------------------------------------------
\echo '== W03'
BEGIN;
UPDATE vw_clientes_ativos
   SET endereco = 'Rua Halfeld, 999'
 WHERE id_pessoa = (SELECT MIN(id_pessoa) FROM vw_clientes_ativos);
SELECT id_pessoa, endereco FROM cliente WHERE endereco = 'Rua Halfeld, 999';
ROLLBACK;

-- ---------------------------------------------------------------------
-- W04 | Inativar pela visão: a linha sai da visão (comportamento esperado)
-- Esperado: UPDATE 1; depois a contagem da visão cai de 38 para 37.
-- ---------------------------------------------------------------------
\echo '== W04'
BEGIN;
UPDATE vw_clientes_ativos SET ativo = false
 WHERE id_pessoa = (SELECT MIN(id_pessoa) FROM vw_clientes_ativos);
SELECT COUNT(*) AS ativos_na_visao FROM vw_clientes_ativos;
ROLLBACK;

-- ---------------------------------------------------------------------
-- W05 | WITH CHECK OPTION barra UPDATE que tira a linha da visão
-- Esperado: barrado.
-- Mensagem:
--   ERROR:  new row violates check option for view "vw_pereciveis"
-- ---------------------------------------------------------------------
\echo '== W05'
UPDATE vw_pereciveis SET perecivel = false
 WHERE nome = 'Alface crespa';

-- ---------------------------------------------------------------------
-- W06 | INSERT pela vw_pereciveis falha: faltam colunas NOT NULL
-- Esperado: barrado por NOT NULL de id_categoria.
-- Mensagem:
--   ERROR:  null value in column "id_categoria" of relation "produto"
--           violates not-null constraint
-- ---------------------------------------------------------------------
\echo '== W06'
INSERT INTO vw_pereciveis (nome, perecivel, estoque_minimo)
VALUES ('Produto de teste', true, 1);

-- ---------------------------------------------------------------------
-- W07 | Visão agregada rejeita UPDATE
-- Esperado: barrado.
-- Mensagem:
--   ERROR:  cannot update view "vw_saldo_caderneta"
--   DETAIL:  Views containing GROUP BY are not automatically updatable.
--   HINT:  To enable updating the view, provide an INSTEAD OF UPDATE trigger or an unconditional ON UPDATE DO INSTEAD rule.
-- ---------------------------------------------------------------------
\echo '== W07'
UPDATE vw_saldo_caderneta SET limite_credito = 0 WHERE id_cliente = 1;

-- ---------------------------------------------------------------------
-- W08 | UPDATE aceito na coluna concedida e CHECK da tabela base mantido
-- Esperado: UPDATE 1 aceito; em seguida o negativo é barrado.
-- Mensagem do segundo:
--   ERROR:  new row for relation "produto" violates check constraint "ck_produto_estoque_minimo"
-- ---------------------------------------------------------------------
\echo '== W08'
BEGIN;
UPDATE vw_pereciveis SET estoque_minimo = estoque_minimo + 1
 WHERE nome = 'Alface crespa';
ROLLBACK;
UPDATE vw_pereciveis SET estoque_minimo = -1 WHERE nome = 'Alface crespa';
