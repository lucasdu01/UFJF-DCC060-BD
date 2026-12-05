-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E4 / Seção 5.1 - Criação das tabelas (PostgreSQL 14 ou superior)
--
-- Executar a partir de um banco vazio, antes de 02_carga.sql.
-- Os DROP iniciais só permitem reexecutar o script durante os testes;
-- em um banco vazio eles não fazem nada.
--
-- Convenções de nomes das restrições:
--   pk_  chave primária        fk_  chave estrangeira
--   uq_  unicidade             ck_  verificação (CHECK)
-- Os comentários indicam a regra de negócio (RNxx, seção 2) ou a
-- restrição da Tabela 3 (Rxx, seção 3.2) implementada.
--
-- Ações referenciais (política geral):
--   ON DELETE RESTRICT  dados históricos (entradas, lotes, saídas,
--                       movimentos da caderneta, conferências) e
--                       cadastros que eles referenciam: não se apaga
--                       um registro que já foi usado.
--   ON DELETE CASCADE   dependentes que não existem sem o dono:
--                       subclasses de Pessoa, agenda de visita,
--                       vínculo fornecedor-produto, itens de
--                       conferência e itens de modelo de pedido.
--   ON UPDATE CASCADE   chave estrangeira composta Lote -> Entrada
--                       (seção 3.3): uma correção do fornecedor da
--                       entrada se propaga para os lotes.
-- =====================================================================

DROP TABLE IF EXISTS item_modelo_pedido, modelo_pedido, item_conferencia,
    conferencia, saida, movimento_caderneta, lote, entrada,
    fornecedor_produto, agenda_visita, fornecedor, produto,
    unidade_medida, categoria, funcionario, cliente, pessoa CASCADE;

-- ---------------------------------------------------------------------
-- Pessoas (especialização total e compartilhada; mapeamento com uma
-- tabela para a superclasse e uma para cada subclasse)
-- ---------------------------------------------------------------------
CREATE TABLE pessoa (
    id_pessoa   INT GENERATED ALWAYS AS IDENTITY,
    nome        VARCHAR(100) NOT NULL,
    telefone    VARCHAR(20),
    cpf         CHAR(11),
    CONSTRAINT pk_pessoa PRIMARY KEY (id_pessoa),
    CONSTRAINT uq_pessoa_cpf UNIQUE (cpf),
    CONSTRAINT ck_pessoa_cpf CHECK (cpf ~ '^[0-9]{11}$')
);

CREATE TABLE cliente (
    id_pessoa       INT,
    limite_credito  NUMERIC(10,2) NOT NULL DEFAULT 0,
    data_cadastro   DATE NOT NULL DEFAULT CURRENT_DATE,
    endereco        VARCHAR(200),
    ativo           BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_cliente PRIMARY KEY (id_pessoa),
    CONSTRAINT fk_cliente_pessoa FOREIGN KEY (id_pessoa)
        REFERENCES pessoa (id_pessoa) ON DELETE CASCADE,
    -- RN06 / R06: limite de crédito maior ou igual a zero
    CONSTRAINT ck_cliente_limite CHECK (limite_credito >= 0)
);

CREATE TABLE funcionario (
    id_pessoa       INT,
    login           VARCHAR(30) NOT NULL,
    senha_hash      VARCHAR(255) NOT NULL,
    cargo           VARCHAR(10) NOT NULL,
    data_admissao   DATE NOT NULL,
    CONSTRAINT pk_funcionario PRIMARY KEY (id_pessoa),
    CONSTRAINT uq_funcionario_login UNIQUE (login),
    CONSTRAINT fk_funcionario_pessoa FOREIGN KEY (id_pessoa)
        REFERENCES pessoa (id_pessoa) ON DELETE CASCADE,
    -- R14: domínio do cargo
    CONSTRAINT ck_funcionario_cargo CHECK (cargo IN ('DONA', 'ATENDENTE'))
);

-- ---------------------------------------------------------------------
-- Catálogo
-- ---------------------------------------------------------------------
CREATE TABLE categoria (
    id_categoria      INT GENERATED ALWAYS AS IDENTITY,
    nome              VARCHAR(60) NOT NULL,
    id_categoria_pai  INT,
    CONSTRAINT pk_categoria PRIMARY KEY (id_categoria),
    CONSTRAINT uq_categoria_nome UNIQUE (nome),
    -- autorrelacionamento "subdivide": nulo para categoria raiz
    CONSTRAINT fk_categoria_pai FOREIGN KEY (id_categoria_pai)
        REFERENCES categoria (id_categoria) ON DELETE RESTRICT,
    -- R15: categoria não pode ser pai de si mesma
    CONSTRAINT ck_categoria_pai CHECK (id_categoria_pai <> id_categoria)
);

CREATE TABLE unidade_medida (
    id_unidade      INT GENERATED ALWAYS AS IDENTITY,
    sigla           VARCHAR(5) NOT NULL,
    descricao       VARCHAR(40) NOT NULL,
    permite_fracao  BOOLEAN NOT NULL,
    CONSTRAINT pk_unidade_medida PRIMARY KEY (id_unidade),
    CONSTRAINT uq_unidade_sigla UNIQUE (sigla)
);

CREATE TABLE produto (
    id_produto      INT GENERATED ALWAYS AS IDENTITY,
    nome            VARCHAR(100) NOT NULL,
    codigo_barras   VARCHAR(14),
    perecivel       BOOLEAN NOT NULL,
    estoque_minimo  NUMERIC(10,3) NOT NULL DEFAULT 0,
    id_categoria    INT NOT NULL,
    id_unidade      INT NOT NULL,
    CONSTRAINT pk_produto PRIMARY KEY (id_produto),
    -- código de barras é único, mas opcional (hortifruti a granel)
    CONSTRAINT uq_produto_codigo_barras UNIQUE (codigo_barras),
    CONSTRAINT ck_produto_codigo_barras CHECK (codigo_barras ~ '^[0-9]{8,14}$'),
    CONSTRAINT ck_produto_estoque_minimo CHECK (estoque_minimo >= 0),
    CONSTRAINT fk_produto_categoria FOREIGN KEY (id_categoria)
        REFERENCES categoria (id_categoria) ON DELETE RESTRICT,
    CONSTRAINT fk_produto_unidade FOREIGN KEY (id_unidade)
        REFERENCES unidade_medida (id_unidade) ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- Fornecedores
-- ---------------------------------------------------------------------
CREATE TABLE fornecedor (
    id_fornecedor  INT GENERATED ALWAYS AS IDENTITY,
    nome           VARCHAR(100) NOT NULL,
    cnpj           CHAR(14) NOT NULL,
    telefone       VARCHAR(20),
    email          VARCHAR(100),
    segmento       VARCHAR(40),
    CONSTRAINT pk_fornecedor PRIMARY KEY (id_fornecedor),
    CONSTRAINT uq_fornecedor_cnpj UNIQUE (cnpj),
    CONSTRAINT ck_fornecedor_cnpj CHECK (cnpj ~ '^[0-9]{14}$'),
    CONSTRAINT ck_fornecedor_email CHECK (email LIKE '_%@_%')
);

-- atributo multivalorado agenda_visita (seção 3.2)
CREATE TABLE agenda_visita (
    id_fornecedor  INT,
    dia_semana     SMALLINT,
    horario        TIME,
    CONSTRAINT pk_agenda_visita PRIMARY KEY (id_fornecedor, dia_semana),
    CONSTRAINT fk_agenda_fornecedor FOREIGN KEY (id_fornecedor)
        REFERENCES fornecedor (id_fornecedor) ON DELETE CASCADE,
    -- R14: dia da semana de 1 (domingo) a 7 (sábado)
    CONSTRAINT ck_agenda_dia CHECK (dia_semana BETWEEN 1 AND 7)
);

-- entidade fraca: produtos que cada fornecedor está autorizado a entregar
CREATE TABLE fornecedor_produto (
    id_fornecedor     INT,
    id_produto        INT,
    custo_referencia  NUMERIC(10,2),
    CONSTRAINT pk_fornecedor_produto PRIMARY KEY (id_fornecedor, id_produto),
    CONSTRAINT fk_fornprod_fornecedor FOREIGN KEY (id_fornecedor)
        REFERENCES fornecedor (id_fornecedor) ON DELETE CASCADE,
    CONSTRAINT fk_fornprod_produto FOREIGN KEY (id_produto)
        REFERENCES produto (id_produto) ON DELETE CASCADE,
    CONSTRAINT ck_fornprod_custo CHECK (custo_referencia >= 0)
);

-- ---------------------------------------------------------------------
-- Estoque
-- ---------------------------------------------------------------------
CREATE TABLE entrada (
    id_entrada      INT GENERATED ALWAYS AS IDENTITY,
    data_entrada    DATE NOT NULL,
    numero_nota     VARCHAR(20),
    id_fornecedor   INT NOT NULL,
    id_funcionario  INT NOT NULL,
    CONSTRAINT pk_entrada PRIMARY KEY (id_entrada),
    -- a mesma nota não pode ser lançada duas vezes para o mesmo fornecedor
    CONSTRAINT uq_entrada_nota UNIQUE (id_fornecedor, numero_nota),
    -- alvo da chave estrangeira composta de lote (RN09 e seção 3.3)
    CONSTRAINT uq_entrada_fornecedor UNIQUE (id_entrada, id_fornecedor),
    CONSTRAINT fk_entrada_fornecedor FOREIGN KEY (id_fornecedor)
        REFERENCES fornecedor (id_fornecedor) ON DELETE RESTRICT,
    CONSTRAINT fk_entrada_funcionario FOREIGN KEY (id_funcionario)
        REFERENCES funcionario (id_pessoa) ON DELETE RESTRICT
);

CREATE TABLE lote (
    id_lote             INT GENERATED ALWAYS AS IDENTITY,
    quantidade_inicial  NUMERIC(10,3) NOT NULL,
    quantidade_atual    NUMERIC(10,3) NOT NULL,
    custo_unitario      NUMERIC(10,2) NOT NULL,
    data_validade       DATE,
    data_registro       DATE NOT NULL DEFAULT CURRENT_DATE,
    id_entrada          INT NOT NULL,
    id_fornecedor       INT NOT NULL,
    id_produto          INT NOT NULL,
    CONSTRAINT pk_lote PRIMARY KEY (id_lote),
    CONSTRAINT ck_lote_qtd_inicial CHECK (quantidade_inicial > 0),
    -- RN01 / R01: saldo do lote nunca negativo
    CONSTRAINT ck_lote_saldo CHECK (quantidade_atual >= 0),
    CONSTRAINT ck_lote_saldo_maximo CHECK (quantidade_atual <= quantidade_inicial),
    CONSTRAINT ck_lote_custo CHECK (custo_unitario >= 0),
    -- seção 3.3: o fornecedor do lote é sempre o fornecedor da entrada
    CONSTRAINT fk_lote_entrada FOREIGN KEY (id_entrada, id_fornecedor)
        REFERENCES entrada (id_entrada, id_fornecedor)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    -- RN09 / R09: só entra produto que o fornecedor está autorizado a entregar
    CONSTRAINT fk_lote_fornecedor_produto FOREIGN KEY (id_fornecedor, id_produto)
        REFERENCES fornecedor_produto (id_fornecedor, id_produto)
        ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- Caderneta (especialização total e exclusiva; mapeamento em tabela
-- única com o discriminador tipo)
-- ---------------------------------------------------------------------
CREATE TABLE movimento_caderneta (
    id_movimento     INT GENERATED ALWAYS AS IDENTITY,
    tipo             VARCHAR(9) NOT NULL,
    data_hora        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    valor            NUMERIC(10,2) NOT NULL,
    descricao        VARCHAR(200),
    forma_pagamento  VARCHAR(8),
    id_cliente       INT NOT NULL,
    id_funcionario   INT NOT NULL,
    CONSTRAINT pk_movimento_caderneta PRIMARY KEY (id_movimento),
    CONSTRAINT fk_movimento_cliente FOREIGN KEY (id_cliente)
        REFERENCES cliente (id_pessoa) ON DELETE RESTRICT,
    CONSTRAINT fk_movimento_funcionario FOREIGN KEY (id_funcionario)
        REFERENCES funcionario (id_pessoa) ON DELETE RESTRICT,
    -- RN04 / R04: todo movimento tem valor maior que zero
    CONSTRAINT ck_movimento_valor CHECK (valor > 0),
    -- R12: domínio do discriminador
    CONSTRAINT ck_movimento_tipo CHECK (tipo IN ('DEBITO', 'PAGAMENTO')),
    -- RN04 / R12: coerência entre o tipo e as colunas de cada subclasse.
    -- Débito: sem forma de pagamento; descrição opcional.
    -- Pagamento: forma de pagamento obrigatória e do domínio; sem descrição.
    -- Os testes IS NULL / IS NOT NULL impedem que a expressão dê NULL
    -- (um CHECK com resultado NULL aceitaria a linha).
    CONSTRAINT ck_movimento_discriminador CHECK (
        (tipo = 'DEBITO'
            AND forma_pagamento IS NULL)
        OR
        (tipo = 'PAGAMENTO'
            AND descricao IS NULL
            AND forma_pagamento IS NOT NULL
            AND forma_pagamento IN ('DINHEIRO', 'PIX', 'DEBITO', 'CREDITO'))
    )
);

CREATE TABLE saida (
    id_saida        INT GENERATED ALWAYS AS IDENTITY,
    data_hora       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    quantidade      NUMERIC(10,3) NOT NULL,
    motivo          VARCHAR(8) NOT NULL,
    id_lote         INT NOT NULL,
    id_funcionario  INT NOT NULL,
    id_debito       INT,
    CONSTRAINT pk_saida PRIMARY KEY (id_saida),
    CONSTRAINT fk_saida_lote FOREIGN KEY (id_lote)
        REFERENCES lote (id_lote) ON DELETE RESTRICT,
    CONSTRAINT fk_saida_funcionario FOREIGN KEY (id_funcionario)
        REFERENCES funcionario (id_pessoa) ON DELETE RESTRICT,
    CONSTRAINT fk_saida_debito FOREIGN KEY (id_debito)
        REFERENCES movimento_caderneta (id_movimento) ON DELETE RESTRICT,
    -- RN01 / R01: toda saída tem quantidade maior que zero
    CONSTRAINT ck_saida_quantidade CHECK (quantidade > 0),
    -- R14: domínio do motivo
    CONSTRAINT ck_saida_motivo CHECK (motivo IN ('CONSUMO', 'VENDA', 'PERDA', 'DESCARTE', 'FIADO')),
    -- R13: saída de fiado se e somente se estiver ligada a um débito
    CONSTRAINT ck_saida_fiado_debito CHECK ((motivo = 'FIADO') = (id_debito IS NOT NULL))
);

-- ---------------------------------------------------------------------
-- Conferência de prateleira
-- ---------------------------------------------------------------------
CREATE TABLE conferencia (
    id_conferencia  INT GENERATED ALWAYS AS IDENTITY,
    data_hora       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tipo            VARCHAR(7) NOT NULL,
    id_funcionario  INT NOT NULL,
    CONSTRAINT pk_conferencia PRIMARY KEY (id_conferencia),
    CONSTRAINT fk_conferencia_funcionario FOREIGN KEY (id_funcionario)
        REFERENCES funcionario (id_pessoa) ON DELETE RESTRICT,
    -- R14: domínio do tipo de conferência
    CONSTRAINT ck_conferencia_tipo CHECK (tipo IN ('PRODUTO', 'GERAL'))
);

CREATE TABLE item_conferencia (
    id_conferencia      INT,
    id_produto          INT,
    saldo_esperado      NUMERIC(10,3) NOT NULL,
    quantidade_contada  NUMERIC(10,3) NOT NULL,
    justificativa       VARCHAR(200),
    CONSTRAINT pk_item_conferencia PRIMARY KEY (id_conferencia, id_produto),
    CONSTRAINT fk_itemconf_conferencia FOREIGN KEY (id_conferencia)
        REFERENCES conferencia (id_conferencia) ON DELETE CASCADE,
    CONSTRAINT fk_itemconf_produto FOREIGN KEY (id_produto)
        REFERENCES produto (id_produto) ON DELETE RESTRICT,
    CONSTRAINT ck_itemconf_saldo CHECK (saldo_esperado >= 0),
    CONSTRAINT ck_itemconf_contada CHECK (quantidade_contada >= 0),
    -- RN03 / R03: divergência exige justificativa (texto em branco não conta)
    CONSTRAINT ck_itemconf_justificativa CHECK (
        quantidade_contada = saldo_esperado
        OR (justificativa IS NOT NULL AND btrim(justificativa) <> '')
    )
);

-- ---------------------------------------------------------------------
-- Pedidos recorrentes (hortifruti)
-- ---------------------------------------------------------------------
CREATE TABLE modelo_pedido (
    id_modelo      INT GENERATED ALWAYS AS IDENTITY,
    descricao      VARCHAR(100) NOT NULL,
    dia_semana     SMALLINT NOT NULL,
    id_fornecedor  INT NOT NULL,
    CONSTRAINT pk_modelo_pedido PRIMARY KEY (id_modelo),
    CONSTRAINT uq_modelo_fornecedor_dia UNIQUE (id_fornecedor, dia_semana),
    CONSTRAINT fk_modelo_fornecedor FOREIGN KEY (id_fornecedor)
        REFERENCES fornecedor (id_fornecedor) ON DELETE CASCADE,
    -- R14: dia da semana de 1 (domingo) a 7 (sábado)
    CONSTRAINT ck_modelo_dia CHECK (dia_semana BETWEEN 1 AND 7)
);

CREATE TABLE item_modelo_pedido (
    id_modelo          INT,
    id_produto         INT,
    quantidade_padrao  NUMERIC(10,3) NOT NULL,
    CONSTRAINT pk_item_modelo_pedido PRIMARY KEY (id_modelo, id_produto),
    CONSTRAINT fk_itemmodelo_modelo FOREIGN KEY (id_modelo)
        REFERENCES modelo_pedido (id_modelo) ON DELETE CASCADE,
    CONSTRAINT fk_itemmodelo_produto FOREIGN KEY (id_produto)
        REFERENCES produto (id_produto) ON DELETE RESTRICT,
    CONSTRAINT ck_itemmodelo_quantidade CHECK (quantidade_padrao > 0)
);
