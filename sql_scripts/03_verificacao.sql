-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E4 / Seção 5.3 - Verificação das restrições (PostgreSQL 14 ou superior)
--
-- Executar depois de 01_esquema.sql e 02_carga.sql, com o psql:
--     psql -d <banco> -f 03_verificacao.sql
-- O psql continua depois de cada erro, então todos os testes rodam.
--
-- Cada teste traz, em comentário:
--   * a regra da seção 2 verificada (RN da Tabela 2, R da Tabela 3 ou
--     RF da Tabela 1);
--   * o resultado esperado;
--   * a mensagem devolvida pelo PostgreSQL 16 quando a violação é
--     barrada (servidor com lc_messages = C, por isso em inglês).
--
-- Os ids são obtidos por subconsulta sobre chaves naturais (CPF, CNPJ,
-- nome, login), sem depender dos valores gerados pelo IDENTITY.
-- Os testes que devem passar ficam entre BEGIN e ROLLBACK, e os que
-- devem ser barrados não alteram nada, então a base carregada termina
-- igual ao início.
--
-- As regras implementadas por gatilho (RN02, RN05, RN07, RN08 e a parte
-- da R13 que confere o tipo do movimento) são testadas na E6, no
-- arquivo 06_triggers.sql.
-- =====================================================================

\set ON_ERROR_STOP off
\set VERBOSITY default

-- =====================================================================
-- 1. RESTRIÇÕES CHECK
-- =====================================================================

-- ---------------------------------------------------------------------
-- T01 | RN01 (R01) - saldo de lote não negativo | UPDATE
-- Esperado: barrado por ck_lote_saldo.
-- Mensagem:
--   ERROR:  new row for relation "lote" violates check constraint "ck_lote_saldo"
-- ---------------------------------------------------------------------
\echo '== T01'
UPDATE lote SET quantidade_atual = -1
WHERE id_lote = (SELECT min(id_lote) FROM lote);

-- ---------------------------------------------------------------------
-- T02 | RN01 (R01) - saída com quantidade maior que zero | INSERT
-- Esperado: barrado por ck_saida_quantidade.
-- Mensagem:
--   ERROR:  new row for relation "saida" violates check constraint "ck_saida_quantidade"
-- ---------------------------------------------------------------------
\echo '== T02'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 0, 'VENDA',
        (SELECT max(id_lote) FROM lote),
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'));

-- ---------------------------------------------------------------------
-- T03 | RN01 (R01) - saldo de lote não passa da quantidade inicial
--       (restrição adicional ck_lote_saldo_maximo) | UPDATE
-- Esperado: barrado por ck_lote_saldo_maximo.
-- Mensagem:
--   ERROR:  new row for relation "lote" violates check constraint "ck_lote_saldo_maximo"
-- ---------------------------------------------------------------------
\echo '== T03'
UPDATE lote SET quantidade_atual = quantidade_inicial + 1
WHERE id_lote = (SELECT min(id_lote) FROM lote);

-- ---------------------------------------------------------------------
-- T04 | RN03 (R03) - divergência sem justificativa | INSERT
-- Esperado: barrado por ck_itemconf_justificativa.
-- Mensagem:
--   ERROR:  new row for relation "item_conferencia" violates check constraint "ck_itemconf_justificativa"
-- ---------------------------------------------------------------------
\echo '== T04'
INSERT INTO item_conferencia (id_conferencia, id_produto, saldo_esperado,
                              quantidade_contada, justificativa)
VALUES ((SELECT max(id_conferencia) FROM conferencia),
        (SELECT id_produto FROM produto WHERE nome = 'Fermento biológico 10g'),
        10, 8, NULL);

-- ---------------------------------------------------------------------
-- T05 | RN03 (R03) - divergência com justificativa em branco | INSERT
-- Esperado: barrado por ck_itemconf_justificativa (btrim recusa texto
-- só com espaços).
-- Mensagem:
--   ERROR:  new row for relation "item_conferencia" violates check constraint "ck_itemconf_justificativa"
-- ---------------------------------------------------------------------
\echo '== T05'
INSERT INTO item_conferencia (id_conferencia, id_produto, saldo_esperado,
                              quantidade_contada, justificativa)
VALUES ((SELECT max(id_conferencia) FROM conferencia),
        (SELECT id_produto FROM produto WHERE nome = 'Fermento biológico 10g'),
        10, 8, '   ');

-- ---------------------------------------------------------------------
-- T06 | RN03 (R03) - divergência com justificativa | INSERT
-- Esperado: aceito (INSERT 0 1); desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T06'
BEGIN;
INSERT INTO item_conferencia (id_conferencia, id_produto, saldo_esperado,
                              quantidade_contada, justificativa)
VALUES ((SELECT max(id_conferencia) FROM conferencia),
        (SELECT id_produto FROM produto WHERE nome = 'Fermento biológico 10g'),
        10, 8, 'Duas unidades avariadas');
ROLLBACK;

-- ---------------------------------------------------------------------
-- T07 | RN04 (R04) - pagamento com valor zero | INSERT
-- Esperado: barrado por ck_movimento_valor.
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_valor"
-- ---------------------------------------------------------------------
\echo '== T07'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, 0, 'PIX',
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T08 | RN04 (R04, R12) - forma de pagamento fora do domínio | INSERT
-- Esperado: barrado por ck_movimento_discriminador.
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_discriminador"
-- ---------------------------------------------------------------------
\echo '== T08'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, 10, 'BOLETO',
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T09 | RN04 (R04, R12) - pagamento sem forma de pagamento | INSERT
-- Esperado: barrado por ck_movimento_discriminador (o IS NOT NULL evita
-- que a expressão resulte em nulo e a linha passe).
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_discriminador"
-- ---------------------------------------------------------------------
\echo '== T09'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, 10, NULL,
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T10 | R12 - débito com forma de pagamento | INSERT
-- Esperado: barrado por ck_movimento_discriminador.
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_discriminador"
-- ---------------------------------------------------------------------
\echo '== T10'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('DEBITO', CURRENT_TIMESTAMP, 10, 'PIX',
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T11 | R12 (seção 3.2) - pagamento com descrição | INSERT
-- Esperado: barrado por ck_movimento_discriminador; descrição é atributo
-- só do débito.
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_discriminador"
-- ---------------------------------------------------------------------
\echo '== T11'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao,
                                 forma_pagamento, id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, 10, 'Parcela de outubro', 'PIX',
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T12 | R12 - tipo de movimento fora do domínio | INSERT
-- Esperado: barrado. A linha viola ck_movimento_discriminador e
-- ck_movimento_tipo; o PostgreSQL avalia as CHECK em ordem alfabética
-- de nome e informa a primeira violada.
-- Mensagem:
--   ERROR:  new row for relation "movimento_caderneta" violates check constraint "ck_movimento_discriminador"
-- ---------------------------------------------------------------------
\echo '== T12'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, id_cliente, id_funcionario)
VALUES ('ESTORNO', CURRENT_TIMESTAMP, 10,
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T13 | RN04 (R04, R12) - pagamento válido e débito com descrição
--       opcional | INSERT
-- Esperado: os dois aceitos (INSERT 0 1); desfeitos pelo ROLLBACK.
-- O pagamento de R$ 1,00 vai para o cliente com maior saldo devedor,
-- para respeitar também a RN05 (que só será conferida pelo gatilho da
-- E6).
-- ---------------------------------------------------------------------
\echo '== T13'
BEGIN;
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
SELECT 'PAGAMENTO', CURRENT_TIMESTAMP, 1.00, 'PIX', id_cliente,
       (SELECT id_pessoa FROM funcionario WHERE login = 'maria')
FROM movimento_caderneta
GROUP BY id_cliente
ORDER BY sum(CASE WHEN tipo = 'DEBITO' THEN valor ELSE -valor END) DESC
LIMIT 1;
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao,
                                 id_cliente, id_funcionario)
VALUES ('DEBITO', CURRENT_TIMESTAMP, 15.50, NULL,
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));
ROLLBACK;

-- ---------------------------------------------------------------------
-- T14 | RN06 (R06) - limite de crédito negativo | UPDATE
-- Esperado: barrado por ck_cliente_limite.
-- Mensagem:
--   ERROR:  new row for relation "cliente" violates check constraint "ck_cliente_limite"
-- ---------------------------------------------------------------------
\echo '== T14'
UPDATE cliente SET limite_credito = -10
WHERE id_pessoa = (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729');

-- ---------------------------------------------------------------------
-- T15 | RN06 (R06) - débito que ultrapassa o limite de crédito | INSERT
-- Esperado: aceito (INSERT 0 1). A RN06 só prevê alerta na aplicação,
-- então o banco não bloqueia. Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T15'
BEGIN;
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao,
                                 id_cliente, id_funcionario)
SELECT 'DEBITO', CURRENT_TIMESTAMP, c.limite_credito + 100,
       'Compra acima do limite', c.id_pessoa,
       (SELECT id_pessoa FROM funcionario WHERE login = 'maria')
FROM cliente c
WHERE c.id_pessoa = (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729');
ROLLBACK;

-- ---------------------------------------------------------------------
-- T16 | R13 - saída FIADO sem débito ligado | INSERT
-- Esperado: barrado por ck_saida_fiado_debito.
-- Mensagem:
--   ERROR:  new row for relation "saida" violates check constraint "ck_saida_fiado_debito"
-- ---------------------------------------------------------------------
\echo '== T16'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario, id_debito)
VALUES (CURRENT_TIMESTAMP, 1, 'FIADO',
        (SELECT max(id_lote) FROM lote),
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'), NULL);

-- ---------------------------------------------------------------------
-- T17 | R13 - saída VENDA ligada a um débito | INSERT
-- Esperado: barrado por ck_saida_fiado_debito.
-- Mensagem:
--   ERROR:  new row for relation "saida" violates check constraint "ck_saida_fiado_debito"
-- ---------------------------------------------------------------------
\echo '== T17'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario, id_debito)
VALUES (CURRENT_TIMESTAMP, 1, 'VENDA',
        (SELECT max(id_lote) FROM lote),
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'),
        (SELECT min(id_movimento) FROM movimento_caderneta WHERE tipo = 'DEBITO'));

-- ---------------------------------------------------------------------
-- T18 | R14 - motivo de saída fora do domínio | INSERT
-- Esperado: barrado por ck_saida_motivo.
-- Mensagem:
--   ERROR:  new row for relation "saida" violates check constraint "ck_saida_motivo"
-- ---------------------------------------------------------------------
\echo '== T18'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 1, 'DOACAO',
        (SELECT max(id_lote) FROM lote),
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'));

-- ---------------------------------------------------------------------
-- T19 | R14 - tipo de conferência fora do domínio | INSERT
-- Esperado: barrado por ck_conferencia_tipo.
-- Mensagem:
--   ERROR:  new row for relation "conferencia" violates check constraint "ck_conferencia_tipo"
-- ---------------------------------------------------------------------
\echo '== T19'
INSERT INTO conferencia (data_hora, tipo, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 'PARCIAL',
        (SELECT id_pessoa FROM funcionario WHERE login = 'ana'));

-- ---------------------------------------------------------------------
-- T20 | R14 - cargo fora do domínio | UPDATE
-- Esperado: barrado por ck_funcionario_cargo.
-- Mensagem:
--   ERROR:  new row for relation "funcionario" violates check constraint "ck_funcionario_cargo"
-- ---------------------------------------------------------------------
\echo '== T20'
UPDATE funcionario SET cargo = 'GERENTE' WHERE login = 'carlos';

-- ---------------------------------------------------------------------
-- T21 | R14 - dia da semana fora de 1 a 7 | INSERT
-- Esperado: barrado por ck_agenda_dia.
-- Mensagem:
--   ERROR:  new row for relation "agenda_visita" violates check constraint "ck_agenda_dia"
-- ---------------------------------------------------------------------
\echo '== T21'
INSERT INTO agenda_visita (id_fornecedor, dia_semana, horario)
VALUES ((SELECT id_fornecedor FROM fornecedor WHERE cnpj = '77888999000107'),
        8, TIME '08:00');

-- ---------------------------------------------------------------------
-- T22 | R15 - categoria como pai de si mesma | UPDATE
-- Esperado: barrado por ck_categoria_pai.
-- Mensagem:
--   ERROR:  new row for relation "categoria" violates check constraint "ck_categoria_pai"
-- ---------------------------------------------------------------------
\echo '== T22'
UPDATE categoria SET id_categoria_pai = id_categoria WHERE nome = 'Verduras';

-- ---------------------------------------------------------------------
-- T23 | RF06 - CPF com formato inválido | INSERT
-- Esperado: barrado por ck_pessoa_cpf (11 dígitos numéricos).
-- Mensagem:
--   ERROR:  new row for relation "pessoa" violates check constraint "ck_pessoa_cpf"
-- ---------------------------------------------------------------------
\echo '== T23'
INSERT INTO pessoa (nome, telefone, cpf)
VALUES ('Cliente de Teste', '32999990000', '123.456.789');

-- ---------------------------------------------------------------------
-- T24 | RF01 - código de barras com formato inválido | INSERT
-- Esperado: barrado por ck_produto_codigo_barras (8 a 14 dígitos).
-- Mensagem:
--   ERROR:  new row for relation "produto" violates check constraint "ck_produto_codigo_barras"
-- ---------------------------------------------------------------------
\echo '== T24'
INSERT INTO produto (nome, codigo_barras, perecivel, estoque_minimo,
                     id_categoria, id_unidade)
VALUES ('Produto de teste', 'ABC123', FALSE, 1,
        (SELECT id_categoria FROM categoria WHERE nome = 'Biscoitos'),
        (SELECT id_unidade FROM unidade_medida WHERE sigla = 'UN'));

-- ---------------------------------------------------------------------
-- T25 | RF03 - e-mail de fornecedor sem arroba | UPDATE
-- Esperado: barrado por ck_fornecedor_email.
-- Mensagem:
--   ERROR:  new row for relation "fornecedor" violates check constraint "ck_fornecedor_email"
-- ---------------------------------------------------------------------
\echo '== T25'
UPDATE fornecedor SET email = 'pedidos.serraverde.com.br'
WHERE cnpj = '11222333000101';

-- ---------------------------------------------------------------------
-- T26 | RF02 - lote com quantidade inicial zero | INSERT
-- Esperado: barrado por ck_lote_qtd_inicial.
-- Mensagem:
--   ERROR:  new row for relation "lote" violates check constraint "ck_lote_qtd_inicial"
-- ---------------------------------------------------------------------
\echo '== T26'
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT 0, 0, 4.30, CURRENT_DATE + 90, CURRENT_DATE, l.id_entrada, l.id_fornecedor, l.id_produto
FROM lote l WHERE l.id_lote = (SELECT max(id_lote) FROM lote);

-- ---------------------------------------------------------------------
-- T27 | RF10 - item de modelo de pedido com quantidade zero | UPDATE
-- Esperado: barrado por ck_itemmodelo_quantidade.
-- Mensagem:
--   ERROR:  new row for relation "item_modelo_pedido" violates check constraint "ck_itemmodelo_quantidade"
-- ---------------------------------------------------------------------
\echo '== T27'
UPDATE item_modelo_pedido SET quantidade_padrao = 0
WHERE id_produto = (SELECT id_produto FROM produto WHERE nome = 'Alface crespa');

-- =====================================================================
-- 2. RESTRIÇÕES NOT NULL
-- =====================================================================

-- ---------------------------------------------------------------------
-- T28 | RF01 - produto sem nome | INSERT
-- Esperado: barrado pelo NOT NULL de produto.nome.
-- Mensagem:
--   ERROR:  null value in column "nome" of relation "produto" violates not-null constraint
-- ---------------------------------------------------------------------
\echo '== T28'
INSERT INTO produto (nome, perecivel, estoque_minimo, id_categoria, id_unidade)
VALUES (NULL, FALSE, 1,
        (SELECT id_categoria FROM categoria WHERE nome = 'Biscoitos'),
        (SELECT id_unidade FROM unidade_medida WHERE sigla = 'UN'));

-- ---------------------------------------------------------------------
-- T29 | R12 - movimento sem tipo | INSERT
-- Esperado: barrado pelo NOT NULL de movimento_caderneta.tipo. Sem ele,
-- o CHECK do discriminador resultaria em nulo e aceitaria a linha.
-- Mensagem:
--   ERROR:  null value in column "tipo" of relation "movimento_caderneta" violates not-null constraint
-- ---------------------------------------------------------------------
\echo '== T29'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, id_cliente, id_funcionario)
VALUES (NULL, CURRENT_TIMESTAMP, 10,
        (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729'),
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- T30 | RF04 - saída sem funcionário responsável | INSERT
-- Esperado: barrado pelo NOT NULL de saida.id_funcionario.
-- Mensagem:
--   ERROR:  null value in column "id_funcionario" of relation "saida" violates not-null constraint
-- ---------------------------------------------------------------------
\echo '== T30'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 1, 'VENDA', (SELECT max(id_lote) FROM lote), NULL);

-- =====================================================================
-- 3. CHAVES PRIMÁRIAS E RESTRIÇÕES UNIQUE
-- =====================================================================

-- ---------------------------------------------------------------------
-- T31 | RF03 - dia de visita repetido para o mesmo fornecedor | INSERT
-- Esperado: barrado pela chave primária composta pk_agenda_visita.
-- Mensagem:
--   ERROR:  duplicate key value violates unique constraint "pk_agenda_visita"
--   DETAIL:  Key (id_fornecedor, dia_semana)=(4, 3) already exists.
-- ---------------------------------------------------------------------
\echo '== T31'
INSERT INTO agenda_visita (id_fornecedor, dia_semana, horario)
VALUES ((SELECT id_fornecedor FROM fornecedor WHERE cnpj = '11222333000101'),
        3, TIME '10:00');

-- ---------------------------------------------------------------------
-- T32 | Chave primária gerada pelo banco (GENERATED ALWAYS) | INSERT
-- Esperado: barrado; o IDENTITY recusa id informado manualmente.
-- Mensagem:
--   ERROR:  cannot insert a non-DEFAULT value into column "id_pessoa"
--   DETAIL:  Column "id_pessoa" is an identity column defined as GENERATED ALWAYS.
--   HINT:  Use OVERRIDING SYSTEM VALUE to override.
-- ---------------------------------------------------------------------
\echo '== T32'
INSERT INTO pessoa (id_pessoa, nome, telefone, cpf)
VALUES (1, 'Cliente de Teste', '32999990000', '99999999999');

-- ---------------------------------------------------------------------
-- T33 | RF06 - CPF repetido | INSERT
-- Esperado: barrado por uq_pessoa_cpf.
-- Mensagem:
--   ERROR:  duplicate key value violates unique constraint "uq_pessoa_cpf"
--   DETAIL:  Key (cpf)=(20000104729) already exists.
-- ---------------------------------------------------------------------
\echo '== T33'
INSERT INTO pessoa (nome, telefone, cpf)
VALUES ('Cliente de Teste', '32999990000', '20000104729');

-- ---------------------------------------------------------------------
-- T34 | RF04 - mesma nota fiscal duas vezes para o mesmo fornecedor
--       | INSERT
-- Esperado: barrado por uq_entrada_nota.
-- Mensagem:
--   ERROR:  duplicate key value violates unique constraint "uq_entrada_nota"
--   DETAIL:  Key (id_fornecedor, numero_nota)=(1, ATACA-001000) already exists.
-- ---------------------------------------------------------------------
\echo '== T34'
INSERT INTO entrada (data_entrada, numero_nota, id_fornecedor, id_funcionario)
SELECT CURRENT_DATE, e.numero_nota, e.id_fornecedor, e.id_funcionario
FROM entrada e
WHERE e.id_entrada = (SELECT min(id_entrada) FROM entrada WHERE numero_nota IS NOT NULL);

-- ---------------------------------------------------------------------
-- T35 | RF04 - mesma nota em fornecedores diferentes | INSERT
-- Esperado: aceito (INSERT 0 1); a unicidade é por fornecedor.
-- Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T35'
BEGIN;
INSERT INTO entrada (data_entrada, numero_nota, id_fornecedor, id_funcionario)
SELECT CURRENT_DATE, e.numero_nota,
       (SELECT id_fornecedor FROM fornecedor WHERE cnpj = '77888999000107'),
       e.id_funcionario
FROM entrada e
WHERE e.id_entrada = (SELECT min(id_entrada) FROM entrada
                      WHERE numero_nota IS NOT NULL
                        AND id_fornecedor <> (SELECT id_fornecedor FROM fornecedor
                                              WHERE cnpj = '77888999000107'));
ROLLBACK;

-- ---------------------------------------------------------------------
-- T36 | RF01 - código de barras repetido | UPDATE
-- Esperado: barrado por uq_produto_codigo_barras.
-- Mensagem:
--   ERROR:  duplicate key value violates unique constraint "uq_produto_codigo_barras"
--   DETAIL:  Key (codigo_barras)=(7890001023757) already exists.
-- ---------------------------------------------------------------------
\echo '== T36'
UPDATE produto
SET codigo_barras = (SELECT codigo_barras FROM produto WHERE nome = 'Arroz tipo 1 5kg')
WHERE nome = 'Feijão carioca 1kg';

-- ---------------------------------------------------------------------
-- T37 | Login de funcionário repetido | UPDATE
-- Esperado: barrado por uq_funcionario_login.
-- Mensagem:
--   ERROR:  duplicate key value violates unique constraint "uq_funcionario_login"
--   DETAIL:  Key (login)=(maria) already exists.
-- ---------------------------------------------------------------------
\echo '== T37'
UPDATE funcionario SET login = 'maria' WHERE login = 'joao';

-- =====================================================================
-- 4. CHAVES ESTRANGEIRAS E AÇÕES REFERENCIAIS
-- =====================================================================

-- ---------------------------------------------------------------------
-- T38 | RN09 (R09) - lote de produto que o fornecedor não entrega
--       | INSERT
-- Esperado: barrado por fk_lote_fornecedor_produto. A Padaria não tem
-- vínculo com o Arroz em fornecedor_produto.
-- Mensagem:
--   ERROR:  insert or update on table "lote" violates foreign key constraint "fk_lote_fornecedor_produto"
--   DETAIL:  Key (id_fornecedor, id_produto)=(7, 3) is not present in table "fornecedor_produto".
-- ---------------------------------------------------------------------
\echo '== T38'
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT 10, 10, 24.90, CURRENT_DATE + 300, e.data_entrada, e.id_entrada, e.id_fornecedor,
       (SELECT id_produto FROM produto WHERE nome = 'Arroz tipo 1 5kg')
FROM entrada e
WHERE e.id_entrada = (SELECT max(e2.id_entrada) FROM entrada e2
                      JOIN fornecedor f ON f.id_fornecedor = e2.id_fornecedor
                      WHERE f.cnpj = '33444555000103');

-- ---------------------------------------------------------------------
-- T39 | RN09 (R09) - lote com fornecedor diferente do da entrada
--       | INSERT
-- Esperado: barrado por fk_lote_entrada (chave composta
-- id_entrada, id_fornecedor). O Atacadão é autorizado a entregar
-- leite, mas a entrada usada é do Laticínios.
-- Mensagem:
--   ERROR:  insert or update on table "lote" violates foreign key constraint "fk_lote_entrada"
--   DETAIL:  Key (id_entrada, id_fornecedor)=(681, 1) is not present in table "entrada".
-- ---------------------------------------------------------------------
\echo '== T39'
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT 10, 10, 4.30, CURRENT_DATE + 90, e.data_entrada, e.id_entrada,
       (SELECT id_fornecedor FROM fornecedor WHERE cnpj = '77888999000107'),
       (SELECT id_produto FROM produto WHERE nome = 'Leite integral 1L')
FROM entrada e
WHERE e.id_entrada = (SELECT max(e2.id_entrada) FROM entrada e2
                      JOIN fornecedor f ON f.id_fornecedor = e2.id_fornecedor
                      WHERE f.cnpj = '22333444000102');

-- ---------------------------------------------------------------------
-- T40 | RF04 - saída de lote inexistente | INSERT
-- Esperado: barrado por fk_saida_lote.
-- Mensagem:
--   ERROR:  insert or update on table "saida" violates foreign key constraint "fk_saida_lote"
--   DETAIL:  Key (id_lote)=(-1) is not present in table "lote".
-- ---------------------------------------------------------------------
\echo '== T40'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 1, 'VENDA', -1,
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'));

-- ---------------------------------------------------------------------
-- T41 | ON DELETE RESTRICT - excluir produto que já tem lotes | DELETE
-- Esperado: barrado. O produto é referenciado com RESTRICT pelos itens
-- de conferência e, via fornecedor_produto, pelos lotes; o PostgreSQL
-- informa a primeira chave estrangeira que impede a exclusão.
-- Mensagem:
--   ERROR:  update or delete on table "produto" violates foreign key constraint "fk_itemconf_produto" on table "item_conferencia"
--   DETAIL:  Key (id_produto)=(28) is still referenced from table "item_conferencia".
-- ---------------------------------------------------------------------
\echo '== T41'
DELETE FROM produto WHERE nome = 'Leite integral 1L';

-- ---------------------------------------------------------------------
-- T42 | ON DELETE RESTRICT - excluir cliente com movimentos na
--       caderneta | DELETE
-- Esperado: barrado por fk_movimento_cliente; o histórico da caderneta
-- não pode ficar sem cliente.
-- Mensagem:
--   ERROR:  update or delete on table "cliente" violates foreign key constraint "fk_movimento_cliente" on table "movimento_caderneta"
--   DETAIL:  Key (id_pessoa)=(5) is still referenced from table "movimento_caderneta".
-- ---------------------------------------------------------------------
\echo '== T42'
DELETE FROM cliente
WHERE id_pessoa = (SELECT id_pessoa FROM pessoa WHERE cpf = '20000104729');

-- ---------------------------------------------------------------------
-- T43 | ON DELETE RESTRICT - excluir funcionário que registrou saídas
--       | DELETE
-- Esperado: barrado. A exclusão da pessoa propaga (CASCADE) para
-- funcionario e cliente, e o RESTRICT das chaves que apontam para
-- funcionario (entradas, saídas, movimentos, conferências) impede.
-- Mensagem:
--   ERROR:  update or delete on table "funcionario" violates foreign key constraint "fk_entrada_funcionario" on table "entrada"
--   DETAIL:  Key (id_pessoa)=(2) is still referenced from table "entrada".
-- ---------------------------------------------------------------------
\echo '== T43'
DELETE FROM pessoa WHERE cpf = '10345678902';

-- ---------------------------------------------------------------------
-- T44 | ON DELETE CASCADE - excluir pessoa sem histórico | DELETE
-- Esperado: aceito. A pessoa recém-cadastrada como cliente é excluída e
-- a linha em cliente sai junto (fk_cliente_pessoa CASCADE).
-- Resultado esperado do SELECT: 0 linhas em cliente para esse CPF.
-- Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T44'
BEGIN;
INSERT INTO pessoa (nome, telefone, cpf)
VALUES ('Cliente de Teste', '32999990000', '99999999999');
INSERT INTO cliente (id_pessoa, limite_credito)
SELECT id_pessoa, 100 FROM pessoa WHERE cpf = '99999999999';
DELETE FROM pessoa WHERE cpf = '99999999999';
SELECT count(*) AS clientes_restantes
FROM cliente c JOIN pessoa p ON p.id_pessoa = c.id_pessoa
WHERE p.cpf = '99999999999';
SELECT count(*) AS clientes_orfaos
FROM cliente c WHERE NOT EXISTS (SELECT 1 FROM pessoa p WHERE p.id_pessoa = c.id_pessoa);
ROLLBACK;

-- ---------------------------------------------------------------------
-- T45 | ON DELETE CASCADE - excluir modelo de pedido | DELETE
-- Esperado: aceito; os itens do modelo saem junto
-- (fk_itemmodelo_modelo CASCADE).
-- Resultado esperado do SELECT: 0 itens para o modelo excluído.
-- Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T45'
BEGIN;
DELETE FROM modelo_pedido WHERE descricao = 'Verduras da terça-feira';
SELECT count(*) AS itens_restantes
FROM item_modelo_pedido i
WHERE NOT EXISTS (SELECT 1 FROM modelo_pedido m WHERE m.id_modelo = i.id_modelo);
ROLLBACK;

-- ---------------------------------------------------------------------
-- T46 | ON DELETE RESTRICT - excluir fornecedor com entradas | DELETE
-- Esperado: barrado. O CASCADE remove agenda, vínculos e modelos, mas
-- as entradas e os lotes do fornecedor são histórico (RESTRICT).
-- Mensagem:
--   ERROR:  update or delete on table "fornecedor" violates foreign key constraint "fk_entrada_fornecedor" on table "entrada"
--   DETAIL:  Key (id_fornecedor)=(2) is still referenced from table "entrada".
-- ---------------------------------------------------------------------
\echo '== T46'
DELETE FROM fornecedor WHERE cnpj = '55666777000105';

-- ---------------------------------------------------------------------
-- T47 | ON UPDATE CASCADE (seção 3.3) - corrigir o fornecedor de uma
--       entrada | UPDATE
-- Esperado: aceito. Uma entrada do Laticínios é atribuída ao Atacadão,
-- que é autorizado a entregar todos os perecíveis; fk_lote_entrada
-- propaga o novo fornecedor para os lotes da entrada.
-- Resultado esperado do SELECT: lotes_com_novo_fornecedor igual a
-- lotes_da_entrada.
-- Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== T47'
SELECT max(e.id_entrada) AS entrada_latic
FROM entrada e JOIN fornecedor f ON f.id_fornecedor = e.id_fornecedor
WHERE f.cnpj = '22333444000102' \gset
BEGIN;
UPDATE entrada
SET id_fornecedor = (SELECT id_fornecedor FROM fornecedor WHERE cnpj = '77888999000107')
WHERE id_entrada = :entrada_latic;
SELECT count(*) AS lotes_da_entrada,
       count(*) FILTER (WHERE l.id_fornecedor = e.id_fornecedor) AS lotes_com_novo_fornecedor
FROM lote l JOIN entrada e ON e.id_entrada = l.id_entrada
WHERE l.id_entrada = :entrada_latic;
ROLLBACK;

-- ---------------------------------------------------------------------
-- T48 | ON UPDATE CASCADE + RN09 - corrigir a entrada para um
--       fornecedor não autorizado | UPDATE
-- Esperado: barrado. O CASCADE leva o novo fornecedor aos lotes, e a
-- chave fk_lote_fornecedor_produto recusa o par fornecedor-produto
-- inexistente: a correção não burla a RN09.
-- Mensagem:
--   ERROR:  insert or update on table "lote" violates foreign key constraint "fk_lote_fornecedor_produto"
--   DETAIL:  Key (id_fornecedor, id_produto)=(2, 33) is not present in table "fornecedor_produto".
-- ---------------------------------------------------------------------
\echo '== T48'
UPDATE entrada
SET id_fornecedor = (SELECT id_fornecedor FROM fornecedor WHERE cnpj = '55666777000105')
WHERE id_entrada = :entrada_latic;

\echo '== FIM'
