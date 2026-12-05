-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E6 / Itens 7.2 e 7.3 - Gatilhos e funções (PostgreSQL 14 ou superior)
--
-- Executar depois de 01 a 05, com o psql:
--     psql -d <banco> -f 06_triggers.sql
-- O script é reexecutável (CREATE OR REPLACE FUNCTION e DROP TRIGGER IF
-- EXISTS). A carga (02_carga.sql) roda antes dos gatilhos e já gera
-- dados que respeitam essas regras, então os gatilhos valem para toda
-- linha inserida ou alterada daqui em diante.
--
-- Por que gatilho e não restrição declarativa:
--   um CHECK só enxerga as colunas da própria linha. Ele não consulta
--   outra tabela, não soma outras linhas e não altera dados. As quatro
--   regras abaixo precisam de uma dessas três coisas:
--
--   regra  o que a regra exige                      por que o CHECK não resolve
--   RN08   saída de lote vencido só por DESCARTE;   a validade está em lote, não em
--          a saída baixa a quantidade do lote        saida; a baixa altera outra tabela
--   RN05   pagamento <= saldo devedor do cliente    o saldo é uma soma de outras
--                                                    linhas de movimento_caderneta
--   RN07   lote perecível com validade posterior    perecivel está em produto,
--          à data do registro                        não em lote
--   RN02   saldo esperado calculado pelos lotes e   o saldo é uma soma sobre lote;
--          conferência imutável depois de gravada    proibir UPDATE/DELETE não é
--                                                    uma condição sobre a linha
--   R13    saída FIADO aponta para um DÉBITO         o tipo está em movimento_caderneta
--          (complemento da ck_saida_fiado_debito)    (uma FK não filtra pelo tipo)
--
-- Convenção: cada função levanta a exceção com a regra no início da
-- mensagem e os valores envolvidos no DETAIL. O código de erro é o
-- padrão do RAISE (P0001, raise_exception).
-- =====================================================================

-- =====================================================================
-- G1 | RN08 e R13 - validação da saída
--   BEFORE INSERT em saida: lote vencido na data da saída só aceita o
--   motivo DESCARTE; saída FIADO só pode apontar para um movimento do
--   tipo DEBITO. Roda antes da gravação, então a linha inválida nem
--   chega a existir.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_saida_valida() RETURNS trigger AS $$
DECLARE
    v_validade  DATE;
    v_tipo_mov  VARCHAR(9);
BEGIN
    SELECT data_validade INTO v_validade
      FROM lote
     WHERE id_lote = NEW.id_lote;

    -- RN08: lote sem validade (limpeza, higiene) nunca vence
    IF v_validade IS NOT NULL
       AND v_validade < NEW.data_hora::date
       AND NEW.motivo <> 'DESCARTE' THEN
        RAISE EXCEPTION 'RN08: lote % está vencido; a saída só é permitida com motivo DESCARTE', NEW.id_lote
              USING DETAIL = format('Validade %s, data da saída %s, motivo %s.',
                                    to_char(v_validade, 'DD/MM/YYYY'),
                                    to_char(NEW.data_hora, 'DD/MM/YYYY'), NEW.motivo);
    END IF;

    -- R13: a CHECK ck_saida_fiado_debito garante que FIADO tem id_debito;
    -- aqui se confere que o movimento referenciado é mesmo um débito
    IF NEW.id_debito IS NOT NULL THEN
        SELECT tipo INTO v_tipo_mov
          FROM movimento_caderneta
         WHERE id_movimento = NEW.id_debito;
        IF v_tipo_mov <> 'DEBITO' THEN
            RAISE EXCEPTION 'R13: a saída FIADO deve apontar para um débito da caderneta'
                  USING DETAIL = format('O movimento %s é do tipo %s.', NEW.id_debito, v_tipo_mov);
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_saida_valida ON saida;
CREATE TRIGGER trg_saida_valida
    BEFORE INSERT ON saida
    FOR EACH ROW
    EXECUTE FUNCTION fn_saida_valida();

-- =====================================================================
-- G2 | RN08 (baixa) e RN01 - baixa automática do lote
--   AFTER INSERT em saida: subtrai a quantidade da saída do saldo do
--   lote. Fica num gatilho AFTER, separado da validação, para só mexer
--   no estoque depois que a saída passou por todas as restrições da
--   própria tabela (CHECK, FK e o gatilho G1). Se a baixa deixar o saldo
--   negativo, a CHECK ck_lote_saldo de lote barra o UPDATE e a saída
--   inteira é desfeita: a RN01 passa a valer também para as saídas.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_saida_baixa_lote() RETURNS trigger AS $$
BEGIN
    UPDATE lote
       SET quantidade_atual = quantidade_atual - NEW.quantidade
     WHERE id_lote = NEW.id_lote;
    RETURN NULL;  -- o retorno de um gatilho AFTER é ignorado
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_saida_baixa_lote ON saida;
CREATE TRIGGER trg_saida_baixa_lote
    AFTER INSERT ON saida
    FOR EACH ROW
    EXECUTE FUNCTION fn_saida_baixa_lote();

-- =====================================================================
-- G3 | RN05 - pagamento limitado ao saldo devedor
--   BEFORE INSERT em movimento_caderneta, só para PAGAMENTO (cláusula
--   WHEN). O saldo devedor é débitos menos pagamentos já registrados.
--   O SELECT ... FOR UPDATE trava a linha do cliente até o fim da
--   transação: dois pagamentos simultâneos do mesmo cliente passam a
--   ser serializados, e o segundo já enxerga o primeiro no saldo (sem
--   a trava, os dois leriam o mesmo saldo e poderiam passar juntos).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_pagamento_limite_saldo() RETURNS trigger AS $$
DECLARE
    v_saldo NUMERIC(10,2);
BEGIN
    PERFORM 1 FROM cliente WHERE id_pessoa = NEW.id_cliente FOR UPDATE;

    SELECT COALESCE(SUM(CASE tipo WHEN 'DEBITO' THEN valor ELSE -valor END), 0)
      INTO v_saldo
      FROM movimento_caderneta
     WHERE id_cliente = NEW.id_cliente;

    IF NEW.valor > v_saldo THEN
        RAISE EXCEPTION 'RN05: o pagamento é maior que o saldo devedor do cliente %', NEW.id_cliente
              USING DETAIL = format('Pagamento de R$ %s; saldo devedor de R$ %s.',
                                    to_char(NEW.valor, 'FM999990.00'),
                                    to_char(v_saldo, 'FM999990.00'));
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_pagamento_limite_saldo ON movimento_caderneta;
CREATE TRIGGER trg_pagamento_limite_saldo
    BEFORE INSERT ON movimento_caderneta
    FOR EACH ROW
    WHEN (NEW.tipo = 'PAGAMENTO')
    EXECUTE FUNCTION fn_pagamento_limite_saldo();

-- =====================================================================
-- G4 | RN07 - validade de lote perecível
--   BEFORE INSERT ou UPDATE (das colunas envolvidas) em lote: produto
--   perecível exige validade preenchida e posterior à data do registro.
--   Produto não perecível pode ter validade longa ou nenhuma.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_lote_validade_perecivel() RETURNS trigger AS $$
DECLARE
    v_perecivel BOOLEAN;
    v_nome      VARCHAR(100);
BEGIN
    SELECT perecivel, nome INTO v_perecivel, v_nome
      FROM produto
     WHERE id_produto = NEW.id_produto;

    IF v_perecivel
       AND (NEW.data_validade IS NULL OR NEW.data_validade <= NEW.data_registro) THEN
        RAISE EXCEPTION 'RN07: lote de produto perecível precisa de validade posterior à data do registro'
              USING DETAIL = format('Produto %s; registro em %s; validade %s.', v_nome,
                                    to_char(NEW.data_registro, 'DD/MM/YYYY'),
                                    COALESCE(to_char(NEW.data_validade, 'DD/MM/YYYY'), 'não informada'));
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_lote_validade_perecivel ON lote;
CREATE TRIGGER trg_lote_validade_perecivel
    BEFORE INSERT OR UPDATE OF data_validade, data_registro, id_produto ON lote
    FOR EACH ROW
    EXECUTE FUNCTION fn_lote_validade_perecivel();

-- =====================================================================
-- G5 | RN02 - saldo esperado calculado pelo banco
--   BEFORE INSERT em item_conferencia: o saldo esperado é sempre a soma
--   das quantidades atuais dos lotes do produto no instante da
--   gravação; o valor enviado pela aplicação é descartado. Como a CHECK
--   ck_itemconf_justificativa (RN03) é avaliada depois dos gatilhos
--   BEFORE, ela compara a quantidade contada com o saldo já calculado.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_itemconf_saldo_esperado() RETURNS trigger AS $$
BEGIN
    SELECT COALESCE(SUM(quantidade_atual), 0)
      INTO NEW.saldo_esperado
      FROM lote
     WHERE id_produto = NEW.id_produto;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_itemconf_saldo_esperado ON item_conferencia;
CREATE TRIGGER trg_itemconf_saldo_esperado
    BEFORE INSERT ON item_conferencia
    FOR EACH ROW
    EXECUTE FUNCTION fn_itemconf_saldo_esperado();

-- =====================================================================
-- G6 | RN02 - conferência imutável
--   BEFORE UPDATE OR DELETE em conferencia e em item_conferencia: a
--   conferência gravada é um registro de auditoria. A mesma função
--   atende às duas tabelas (TG_TABLE_NAME e TG_OP informam onde e o que
--   foi tentado). Excluir uma conferência também é barrado pelo
--   gatilho dos itens, porque o ON DELETE CASCADE tenta apagá-los.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_conferencia_imutavel() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'RN02: conferência gravada não pode ser alterada nem excluída'
          USING DETAIL = format('Operação %s em %s, conferência %s.',
                                TG_OP, TG_TABLE_NAME, OLD.id_conferencia);
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_conferencia_imutavel ON conferencia;
CREATE TRIGGER trg_conferencia_imutavel
    BEFORE UPDATE OR DELETE ON conferencia
    FOR EACH ROW
    EXECUTE FUNCTION fn_conferencia_imutavel();

DROP TRIGGER IF EXISTS trg_itemconf_imutavel ON item_conferencia;
CREATE TRIGGER trg_itemconf_imutavel
    BEFORE UPDATE OR DELETE ON item_conferencia
    FOR EACH ROW
    EXECUTE FUNCTION fn_conferencia_imutavel();

-- =====================================================================
-- 7.3 VERIFICAÇÃO DOS GATILHOS (mesmo padrão do 03_verificacao.sql)
--   Cada teste traz a regra, o resultado esperado e a mensagem do
--   PostgreSQL 16 (lc_messages = C; o texto da exceção é nosso). Os
--   números e datas do DETAIL vêm da execução de 04/12/2026 e mudam com
--   a data da carga, que é relativa a CURRENT_DATE; o texto do ERROR é
--   fixo. Na transcrição foi omitida a linha CONTEXT, que só indica a
--   função e a linha do RAISE. Os
--   casos que devem passar ficam entre BEGIN e ROLLBACK; os barrados não
--   alteram nada. A base termina igual ao início.
-- =====================================================================
\set ON_ERROR_STOP off
\set VERBOSITY default

-- ---------------------------------------------------------------------
-- V01 | Catálogo: gatilhos criados
-- Esperado: 7 gatilhos, nas tabelas e momentos descritos acima.
-- ---------------------------------------------------------------------
\echo '== V01'
SELECT event_object_table AS tabela, trigger_name AS gatilho,
       action_timing AS momento, string_agg(event_manipulation, '/' ORDER BY event_manipulation) AS eventos
  FROM information_schema.triggers
 WHERE trigger_schema = current_schema()
 GROUP BY event_object_table, trigger_name, action_timing
 ORDER BY tabela, gatilho;

-- lote vencido que ainda tem saldo: usado nos testes da RN08
SELECT min(id_lote) AS lote_vencido
  FROM lote
 WHERE data_validade < CURRENT_DATE AND quantidade_atual > 0 \gset

-- ---------------------------------------------------------------------
-- V02 | RN08 - venda de lote vencido | INSERT
-- Esperado: barrado por trg_saida_valida.
-- Mensagem:
--   ERROR:  RN08: lote 3 está vencido; a saída só é permitida com motivo DESCARTE
--   DETAIL:  Validade 08/06/2025, data da saída 04/12/2026, motivo VENDA.
-- ---------------------------------------------------------------------
\echo '== V02'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 1, 'VENDA', :lote_vencido,
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'));

-- ---------------------------------------------------------------------
-- V03 | RN08 - descarte do mesmo lote vencido, com baixa automática
--       | INSERT
-- Esperado: aceito (INSERT 0 1). O saldo do lote vai a zero pelo
-- gatilho trg_saida_baixa_lote. Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== V03'
BEGIN;
SELECT id_lote, quantidade_atual AS saldo_antes FROM lote WHERE id_lote = :lote_vencido;
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
SELECT CURRENT_TIMESTAMP, quantidade_atual, 'DESCARTE', id_lote,
       (SELECT id_pessoa FROM funcionario WHERE login = 'maria')
  FROM lote WHERE id_lote = :lote_vencido;
SELECT id_lote, quantidade_atual AS saldo_depois FROM lote WHERE id_lote = :lote_vencido;
ROLLBACK;

-- lote dentro da validade com saldo de pelo menos 2 unidades
SELECT min(id_lote) AS lote_ok
  FROM lote
 WHERE (data_validade IS NULL OR data_validade >= CURRENT_DATE)
   AND quantidade_atual >= 2 \gset

-- ---------------------------------------------------------------------
-- V04 | RN08 e RN01 - venda de lote válido, com baixa automática
--       | INSERT
-- Esperado: aceito (INSERT 0 1); o saldo do lote cai 1 unidade.
-- Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== V04'
BEGIN;
SELECT id_lote, quantidade_atual AS saldo_antes FROM lote WHERE id_lote = :lote_ok;
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 1, 'VENDA', :lote_ok,
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'));
SELECT id_lote, quantidade_atual AS saldo_depois FROM lote WHERE id_lote = :lote_ok;
ROLLBACK;

-- ---------------------------------------------------------------------
-- V05 | RN01 via baixa - venda maior que o saldo do lote | INSERT
-- Esperado: barrado. A baixa deixaria o saldo negativo e a CHECK
-- ck_lote_saldo recusa o UPDATE feito pelo gatilho; a saída também é
-- desfeita.
-- Mensagem:
--   ERROR:  new row for relation "lote" violates check constraint "ck_lote_saldo"
-- ---------------------------------------------------------------------
\echo '== V05'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario)
SELECT CURRENT_TIMESTAMP, quantidade_atual + 1, 'VENDA', id_lote,
       (SELECT id_pessoa FROM funcionario WHERE login = 'joao')
  FROM lote WHERE id_lote = :lote_ok;

-- ---------------------------------------------------------------------
-- V06 | R13 - saída FIADO ligada a um pagamento | INSERT
-- Esperado: barrado por trg_saida_valida. A CHECK ck_saida_fiado_debito
-- aceita a linha (FIADO com id_debito preenchido), mas o movimento
-- apontado é um PAGAMENTO.
-- Mensagem:
--   ERROR:  R13: a saída FIADO deve apontar para um débito da caderneta
--   DETAIL:  O movimento 9246 é do tipo PAGAMENTO.
-- ---------------------------------------------------------------------
\echo '== V06'
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario, id_debito)
VALUES (CURRENT_TIMESTAMP, 1, 'FIADO', :lote_ok,
        (SELECT id_pessoa FROM funcionario WHERE login = 'joao'),
        (SELECT min(id_movimento) FROM movimento_caderneta WHERE tipo = 'PAGAMENTO'));

-- cliente com o maior saldo devedor: usado nos testes da RN05
SELECT id_cliente AS cli,
       sum(CASE tipo WHEN 'DEBITO' THEN valor ELSE -valor END) AS saldo_cli
  FROM movimento_caderneta
 GROUP BY id_cliente
 ORDER BY saldo_cli DESC, id_cliente
 LIMIT 1 \gset

-- ---------------------------------------------------------------------
-- V07 | RN05 - pagamento maior que o saldo devedor | INSERT
-- Esperado: barrado por trg_pagamento_limite_saldo (R$ 0,01 acima do
-- saldo).
-- Mensagem:
--   ERROR:  RN05: o pagamento é maior que o saldo devedor do cliente 6
--   DETAIL:  Pagamento de R$ 2055.24; saldo devedor de R$ 2055.23.
-- ---------------------------------------------------------------------
\echo '== V07'
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, :saldo_cli + 0.01, 'PIX', :cli,
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));

-- ---------------------------------------------------------------------
-- V08 | RN05 - pagamento que quita exatamente o saldo | INSERT
-- Esperado: aceito (INSERT 0 1); o saldo devedor do cliente vai a zero
-- (conferido pela visão vw_saldo_caderneta). Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== V08'
BEGIN;
INSERT INTO movimento_caderneta (tipo, data_hora, valor, forma_pagamento,
                                 id_cliente, id_funcionario)
VALUES ('PAGAMENTO', CURRENT_TIMESTAMP, :saldo_cli, 'PIX', :cli,
        (SELECT id_pessoa FROM funcionario WHERE login = 'maria'));
SELECT id_cliente, saldo_devedor FROM vw_saldo_caderneta WHERE id_cliente = :cli;
ROLLBACK;

-- ---------------------------------------------------------------------
-- V09 | RN07 - lote perecível com validade igual à data do registro
--       | INSERT
-- Esperado: barrado por trg_lote_validade_perecivel. A entrada usada é
-- a mais recente do Hortifruti, que entrega a alface.
-- Mensagem:
--   ERROR:  RN07: lote de produto perecível precisa de validade posterior à data do registro
--   DETAIL:  Produto Alface crespa; registro em 27/11/2026; validade 27/11/2026.
-- ---------------------------------------------------------------------
\echo '== V09'
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT 30, 30, 1.80, e.data_entrada, e.data_entrada, e.id_entrada, e.id_fornecedor,
       (SELECT id_produto FROM produto WHERE nome = 'Alface crespa')
  FROM entrada e
 WHERE e.id_entrada = (SELECT max(e2.id_entrada) FROM entrada e2
                         JOIN fornecedor f ON f.id_fornecedor = e2.id_fornecedor
                        WHERE f.cnpj = '11222333000101');

-- ---------------------------------------------------------------------
-- V10 | RN07 - o mesmo lote com validade de 5 dias | INSERT
-- Esperado: aceito (INSERT 0 1). Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== V10'
BEGIN;
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT 30, 30, 1.80, e.data_entrada + 5, e.data_entrada, e.id_entrada, e.id_fornecedor,
       (SELECT id_produto FROM produto WHERE nome = 'Alface crespa')
  FROM entrada e
 WHERE e.id_entrada = (SELECT max(e2.id_entrada) FROM entrada e2
                         JOIN fornecedor f ON f.id_fornecedor = e2.id_fornecedor
                        WHERE f.cnpj = '11222333000101');
ROLLBACK;

-- ---------------------------------------------------------------------
-- V11 | RN02 - saldo esperado calculado pelo banco | INSERT
-- Esperado: aceito (INSERT 0 1). A aplicação envia saldo_esperado = 0,
-- o gatilho troca pela soma dos lotes, e as duas colunas do SELECT
-- ficam iguais. A quantidade contada é igual ao saldo, então a RN03
-- não exige justificativa. Desfeito pelo ROLLBACK.
-- ---------------------------------------------------------------------
\echo '== V11'
BEGIN;
INSERT INTO conferencia (data_hora, tipo, id_funcionario)
VALUES (CURRENT_TIMESTAMP, 'PRODUTO', (SELECT id_pessoa FROM funcionario WHERE login = 'ana'));
INSERT INTO item_conferencia (id_conferencia, id_produto, saldo_esperado,
                              quantidade_contada, justificativa)
SELECT (SELECT max(id_conferencia) FROM conferencia), p.id_produto, 0,
       (SELECT sum(quantidade_atual) FROM lote l WHERE l.id_produto = p.id_produto), NULL
  FROM produto p WHERE p.nome = 'Arroz tipo 1 5kg';
SELECT i.saldo_esperado,
       (SELECT sum(l.quantidade_atual) FROM lote l WHERE l.id_produto = i.id_produto) AS soma_dos_lotes
  FROM item_conferencia i
 WHERE i.id_conferencia = (SELECT max(id_conferencia) FROM conferencia);
ROLLBACK;

-- ---------------------------------------------------------------------
-- V12 | RN02 - alterar a quantidade contada de uma conferência gravada
--       | UPDATE
-- Esperado: barrado por trg_itemconf_imutavel.
-- Mensagem:
--   ERROR:  RN02: conferência gravada não pode ser alterada nem excluída
--   DETAIL:  Operação UPDATE em item_conferencia, conferência 1.
-- ---------------------------------------------------------------------
\echo '== V12'
UPDATE item_conferencia SET quantidade_contada = quantidade_contada + 1
 WHERE id_conferencia = (SELECT min(id_conferencia) FROM conferencia)
   AND id_produto = (SELECT min(id_produto) FROM item_conferencia
                      WHERE id_conferencia = (SELECT min(id_conferencia) FROM conferencia));

-- ---------------------------------------------------------------------
-- V13 | RN02 - excluir uma conferência gravada | DELETE
-- Esperado: barrado por trg_conferencia_imutavel.
-- Mensagem:
--   ERROR:  RN02: conferência gravada não pode ser alterada nem excluída
--   DETAIL:  Operação DELETE em conferencia, conferência 1.
-- ---------------------------------------------------------------------
\echo '== V13'
DELETE FROM conferencia WHERE id_conferencia = (SELECT min(id_conferencia) FROM conferencia);

\echo '== FIM'
