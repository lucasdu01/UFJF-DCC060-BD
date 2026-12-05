-- =====================================================================
-- DCC060 - Trabalho Prático 2026.3 - Grupo 02
-- E4 / Seção 5.2 - Carga de dados (PostgreSQL 14 ou superior)
--
-- Executar depois de 01_esquema.sql, no mesmo banco.
--
-- Organização:
--   1. Cadastros com volume pequeno, inseridos explicitamente
--      (pessoas, catálogo, fornecedores, vínculos).
--   2. Movimentação gerada por script com generate_series e random()
--      cobrindo os últimos 2 anos até ontem (datas relativas a
--      CURRENT_DATE, para que consultas como "lotes que vencem nos
--      próximos dias" façam sentido em qualquer data de execução):
--        entrada ............    681 linhas
--        lote ...............  3.594 linhas
--        saida .............. 233.884 linhas (tabela usada nos
--                             experimentos de índice da seção 8)
--        movimento_caderneta ~9.950 linhas (débitos do fiado e
--                             pagamentos mensais; 9.943 na execução de
--                             29/11/2026). O "~" indica que a contagem
--                             varia com a data de execução: os
--                             pagamentos caem entre os dias 5 e 10 de
--                             cada mês, e o número de meses fechados no
--                             período depende de CURRENT_DATE.
--        conferencia ........ 36 conferências com 667 itens
--   3. ANALYZE ao final.
--
-- Os gatilhos da E6 (RN02, RN05, RN07 e RN08) ainda não existem nesta
-- etapa, então a carga já gera dados que respeitam essas regras:
--   RN07  lote perecível tem validade posterior à data de registro;
--   RN08  saída de lote vencido só com motivo DESCARTE, e a quantidade
--         atual de cada lote é calculada aqui a partir das saídas;
--   RN05  cada pagamento é no máximo o saldo devedor do cliente;
--   RN02  o saldo esperado de cada item de conferência é a soma das
--         quantidades atuais dos lotes do produto naquele instante.
-- Também são respeitadas a R11 (toda pessoa é cliente, funcionário ou
-- os dois), a R13 (saída FIADO ligada a um débito), a RN10 (modelo de
-- pedido só com verduras) e a R16 (quantidade fracionária só em
-- produto cuja unidade permite fração).
-- =====================================================================

-- semente fixa: a mesma execução gera sempre os mesmos dados aleatórios
SELECT setseed(0.2026);

-- período da movimentação: d0 (730 dias atrás) até d1 (ontem)
CREATE TEMP TABLE param AS
SELECT CURRENT_DATE - 730 AS d0, CURRENT_DATE - 1 AS d1,
       3.3 AS fator;  -- multiplica o tamanho típico dos lotes (volume de saídas)

-- =====================================================================
-- 1. CADASTROS
-- =====================================================================

-- ---------------------------------------------------------------------
-- Pessoas: 4 funcionários e 40 clientes; Ana Clara é funcionária e
-- cliente ao mesmo tempo (especialização compartilhada)
-- ---------------------------------------------------------------------
INSERT INTO pessoa (nome, telefone, cpf) VALUES
    ('Maria Aparecida Souza',  '32991110001', '10345678901'),
    ('João Pedro Lima',        '32991110002', '10345678902'),
    ('Ana Clara Ribeiro',      '32991110003', '10345678903'),
    ('Carlos Henrique Dias',   '32991110004', '10345678904');

INSERT INTO funcionario (id_pessoa, login, senha_hash, cargo, data_admissao)
SELECT p.id_pessoa, f.login, '$2b$12$' || md5(f.login), f.cargo, f.admissao
FROM pessoa p
JOIN (VALUES
    ('10345678901', 'maria',  'DONA',      DATE '2015-03-02'),
    ('10345678902', 'joao',   'ATENDENTE', DATE '2019-08-12'),
    ('10345678903', 'ana',    'ATENDENTE', DATE '2021-02-01'),
    ('10345678904', 'carlos', 'ATENDENTE', DATE '2023-05-15')
) AS f(cpf, login, cargo, admissao) ON f.cpf = p.cpf;

-- 39 clientes novos, com nomes formados por combinação de listas;
-- alguns sem CPF ou sem telefone (atributos opcionais)
INSERT INTO pessoa (nome, telefone, cpf)
SELECT
    (ARRAY['José','Antônio','Francisca','Luiz','Marcos','Adriana','Paulo',
           'Juliana','Pedro','Márcia','Rafael','Sandra','Lucas','Patrícia',
           'Gabriel','Aline','Rodrigo','Camila','Fernando','Beatriz'])[1 + (i - 1) % 20]
    || ' ' ||
    (ARRAY['Silva','Santos','Oliveira','Pereira','Costa','Rodrigues','Almeida',
           'Nascimento','Ferreira','Carvalho','Gomes','Martins','Rocha'])[1 + (i * 7) % 13],
    CASE WHEN i % 9 = 0 THEN NULL ELSE '3298' || lpad((100000 + i * 3571)::text, 7, '0') END,
    CASE WHEN i % 11 = 0 THEN NULL ELSE to_char(20000000000 + i * 104729, 'FM00000000000') END
FROM generate_series(1, 39) AS i;

-- clientes: os 39 novos e a atendente Ana Clara
INSERT INTO cliente (id_pessoa, limite_credito, data_cadastro, endereco, ativo)
SELECT p.id_pessoa,
       50 * (2 + (p.id_pessoa * 7) % 15),                       -- 100 a 800
       CASE WHEN p.id_pessoa % 4 = 0
            THEN (SELECT d0 FROM param) + (p.id_pessoa * 37) % 400  -- cadastrados durante o período
            ELSE (SELECT d0 FROM param) - (p.id_pessoa * 53) % 900  -- antes do período
       END,
       CASE WHEN p.id_pessoa % 5 = 0 THEN NULL
            ELSE 'Rua ' || (ARRAY['Halfeld','Batista de Oliveira','São Mateus','Santo Antônio',
                                  'Espírito Santo','Chanceler Oswaldo Aranha'])[1 + p.id_pessoa % 6]
                 || ', ' || (10 + p.id_pessoa * 13) END,
       p.id_pessoa NOT IN (17, 29)                              -- dois clientes inativos
FROM pessoa p
WHERE p.id_pessoa NOT IN (SELECT id_pessoa FROM funcionario)
   OR p.cpf = '10345678903';

-- ---------------------------------------------------------------------
-- Catálogo
-- ---------------------------------------------------------------------
INSERT INTO unidade_medida (sigla, descricao, permite_fracao) VALUES
    ('UN', 'Unidade',    FALSE),
    ('Kg', 'Quilograma', TRUE),
    ('L',  'Litro',      TRUE);

INSERT INTO categoria (nome) VALUES
    ('Hortifruti'), ('Laticínios e Frios'), ('Padaria'), ('Mercearia'),
    ('Bebidas'), ('Limpeza'), ('Higiene');

INSERT INTO categoria (nome, id_categoria_pai)
SELECT s.nome, c.id_categoria
FROM (VALUES
    ('Verduras', 'Hortifruti'), ('Frutas', 'Hortifruti'), ('Legumes', 'Hortifruti'),
    ('Leites e Derivados', 'Laticínios e Frios'), ('Queijos e Frios', 'Laticínios e Frios'),
    ('Pães e Bolos', 'Padaria'),
    ('Grãos e Farinhas', 'Mercearia'), ('Massas', 'Mercearia'),
    ('Enlatados e Conservas', 'Mercearia'), ('Óleos e Temperos', 'Mercearia'),
    ('Biscoitos', 'Mercearia'),
    ('Refrigerantes', 'Bebidas'), ('Águas e Sucos', 'Bebidas'), ('Cervejas', 'Bebidas')
) AS s(nome, pai)
JOIN categoria c ON c.nome = s.pai;

-- Tabela auxiliar com os parâmetros de geração de cada produto:
--   val_min/val_max  validade em dias após o registro (NULL = sem validade)
--   q_lote           quantidade típica de um lote
--   v_min/v_max      quantidade típica de uma saída
--   forn             fornecedor que entrega o produto
--   marca            FALTA (deixou de ser entregue e zerou o estoque),
--                    ENCALHADO (um lote, nenhuma saída),
--                    SEM_LOTE (só no catálogo)
CREATE TEMP TABLE produto_base (
    nome text, categoria text, sigla text, perecivel boolean,
    val_min int, val_max int, custo numeric, q_lote numeric,
    v_min numeric, v_max numeric, forn text, marca text
);
INSERT INTO produto_base VALUES
    -- hortifruti (perecível, sem código de barras)
    ('Alface crespa',            'Verduras', 'UN', TRUE,   4,   6,  1.80,  30, 1, 2, 'HORTI', NULL),
    ('Couve manteiga (maço)',    'Verduras', 'UN', TRUE,   4,   6,  1.50,  25, 1, 2, 'HORTI', NULL),
    ('Cheiro-verde (maço)',      'Verduras', 'UN', TRUE,   4,   7,  1.20,  30, 1, 2, 'HORTI', NULL),
    ('Rúcula (maço)',            'Verduras', 'UN', TRUE,   3,   5,  2.00,  20, 1, 1, 'HORTI', NULL),
    ('Espinafre (maço)',         'Verduras', 'UN', TRUE,   3,   5,  2.50,  15, 1, 1, 'HORTI', NULL),
    ('Banana prata',             'Frutas',   'Kg', TRUE,   5,   8,  4.50,  40, 0.5, 2.0, 'HORTI', NULL),
    ('Maçã gala',                'Frutas',   'Kg', TRUE,  10,  20,  7.90,  25, 0.4, 1.5, 'HORTI', NULL),
    ('Laranja pera',             'Frutas',   'Kg', TRUE,  10,  15,  3.20,  40, 1.0, 3.0, 'HORTI', NULL),
    ('Mamão formosa',            'Frutas',   'Kg', TRUE,   5,   8,  4.00,  25, 1.0, 2.5, 'HORTI', NULL),
    ('Limão taiti',              'Frutas',   'Kg', TRUE,  10,  20,  3.50,  15, 0.3, 1.0, 'HORTI', NULL),
    ('Tomate',                   'Legumes',  'Kg', TRUE,   6,  10,  5.50,  40, 0.5, 2.0, 'HORTI', NULL),
    ('Batata inglesa',           'Legumes',  'Kg', TRUE,  20,  30,  3.80,  50, 1.0, 3.0, 'HORTI', NULL),
    ('Cebola',                   'Legumes',  'Kg', TRUE,  25,  40,  4.20,  35, 0.5, 2.0, 'HORTI', NULL),
    ('Cenoura',                  'Legumes',  'Kg', TRUE,  12,  20,  3.90,  25, 0.5, 1.5, 'HORTI', NULL),
    ('Abobrinha',                'Legumes',  'Kg', TRUE,   6,  10,  4.50,  15, 0.3, 1.2, 'HORTI', NULL),
    -- laticínios e frios (perecível)
    ('Leite integral 1L',        'Leites e Derivados', 'UN', TRUE,  90, 120,  4.30, 120, 1, 4, 'LATIC', NULL),
    ('Iogurte natural 170g',     'Leites e Derivados', 'UN', TRUE,  25,  35,  2.10,  40, 1, 3, 'LATIC', NULL),
    ('Manteiga 200g',            'Leites e Derivados', 'UN', TRUE,  60,  90,  9.50,  24, 1, 1, 'LATIC', NULL),
    ('Requeijão 200g',           'Leites e Derivados', 'UN', TRUE,  40,  60,  6.80,  24, 1, 2, 'LATIC', NULL),
    ('Queijo minas frescal',     'Queijos e Frios',    'Kg', TRUE,  10,  15, 28.00,   8, 0.20, 0.60, 'LATIC', NULL),
    ('Mussarela fatiada',        'Queijos e Frios',    'Kg', TRUE,  20,  30, 35.00,   6, 0.15, 0.50, 'LATIC', NULL),
    ('Presunto fatiado',         'Queijos e Frios',    'Kg', TRUE,  15,  25, 30.00,   6, 0.15, 0.50, 'LATIC', NULL),
    -- padaria (perecível)
    ('Pão francês',              'Pães e Bolos', 'Kg', TRUE,   2,   3, 12.00,  20, 0.20, 1.00, 'PADAR', NULL),
    ('Pão de forma 500g',        'Pães e Bolos', 'UN', TRUE,   7,  10,  7.50,  20, 1, 1, 'PADAR', NULL),
    ('Bolo de fubá',             'Pães e Bolos', 'UN', TRUE,   4,   6, 15.00,   6, 1, 1, 'PADAR', NULL),
    -- mercearia (não perecível, com validade longa)
    ('Arroz tipo 1 5kg',         'Grãos e Farinhas', 'UN', FALSE, 300, 540, 24.90, 30, 1, 1, 'DISTR', NULL),
    ('Feijão carioca 1kg',       'Grãos e Farinhas', 'UN', FALSE, 180, 360,  7.50, 40, 1, 2, 'DISTR', NULL),
    ('Açúcar cristal 1kg',       'Grãos e Farinhas', 'UN', FALSE, 360, 720,  4.20, 40, 1, 2, 'DISTR', NULL),
    ('Café torrado 500g',        'Grãos e Farinhas', 'UN', FALSE, 180, 300, 16.90, 30, 1, 1, 'DISTR', NULL),
    ('Farinha de trigo 1kg',     'Grãos e Farinhas', 'UN', FALSE, 120, 180,  5.20, 20, 1, 1, 'DISTR', NULL),
    ('Fermento biológico 10g',   'Grãos e Farinhas', 'UN', FALSE, 120, 180,  1.90, 20, 1, 2, 'DISTR', 'SEM_LOTE'),
    ('Macarrão espaguete 500g',  'Massas',           'UN', FALSE, 360, 540,  4.50, 40, 1, 2, 'DISTR', NULL),
    ('Macarrão parafuso 500g',   'Massas',           'UN', FALSE, 360, 540,  4.50, 30, 1, 2, 'DISTR', NULL),
    ('Extrato de tomate 340g',   'Enlatados e Conservas', 'UN', FALSE, 360, 720,  3.20, 40, 1, 2, 'DISTR', NULL),
    ('Milho verde em lata',      'Enlatados e Conservas', 'UN', FALSE, 540, 720,  3.90, 24, 1, 2, 'DISTR', NULL),
    ('Sardinha em lata',         'Enlatados e Conservas', 'UN', FALSE, 540, 720,  6.50, 24, 1, 2, 'DISTR', NULL),
    ('Leite condensado 395g',    'Enlatados e Conservas', 'UN', FALSE, 300, 360,  6.90, 24, 1, 1, 'DISTR', 'FALTA'),
    ('Molho de pimenta artesanal','Enlatados e Conservas','UN', FALSE, 800, 900, 12.00,  6, 1, 1, 'ATACA', 'ENCALHADO'),
    ('Óleo de soja 900ml',       'Óleos e Temperos', 'UN', FALSE, 300, 450,  7.20, 40, 1, 2, 'DISTR', NULL),
    ('Sal refinado 1kg',         'Óleos e Temperos', 'UN', FALSE, 720, 900,  2.50, 20, 1, 1, 'DISTR', NULL),
    ('Azeite extra virgem 500ml','Óleos e Temperos', 'UN', FALSE, 540, 720, 32.00,  6, 1, 1, 'ATACA', NULL),
    ('Biscoito cream cracker',   'Biscoitos',        'UN', FALSE, 180, 270,  4.80, 30, 1, 2, 'DISTR', NULL),
    ('Biscoito recheado',        'Biscoitos',        'UN', FALSE, 180, 270,  2.90, 40, 1, 3, 'DISTR', NULL),
    -- bebidas
    ('Refrigerante cola 2L',     'Refrigerantes', 'UN', FALSE, 120, 180,  9.50,  48, 1, 2, 'BEBID', NULL),
    ('Refrigerante guaraná 2L',  'Refrigerantes', 'UN', FALSE, 120, 180,  7.80,  48, 1, 2, 'BEBID', NULL),
    ('Água mineral 500ml',       'Águas e Sucos', 'UN', FALSE, 360, 540,  1.50,  96, 1, 6, 'BEBID', NULL),
    ('Suco de uva integral 1L',  'Águas e Sucos', 'UN', FALSE, 300, 360, 14.00,  12, 1, 1, 'BEBID', NULL),
    ('Cerveja lata 350ml',       'Cervejas',      'UN', FALSE, 180, 270,  3.80, 120, 1, 12, 'BEBID', NULL),
    -- limpeza e higiene (sem validade)
    ('Detergente 500ml',         'Limpeza', 'UN', FALSE, NULL, NULL,  2.30, 40, 1, 2, 'LIMPA', NULL),
    ('Sabão em pó 1kg',          'Limpeza', 'UN', FALSE, NULL, NULL, 14.90, 12, 1, 1, 'LIMPA', NULL),
    ('Água sanitária 1L',        'Limpeza', 'UN', FALSE, NULL, NULL,  3.50, 24, 1, 2, 'LIMPA', NULL),
    ('Esponja dupla face',       'Limpeza', 'UN', FALSE, NULL, NULL,  1.50, 30, 1, 2, 'LIMPA', NULL),
    ('Papel higiênico 4 rolos',  'Higiene', 'UN', FALSE, NULL, NULL,  6.90, 30, 1, 1, 'LIMPA', NULL),
    ('Sabonete 85g',             'Higiene', 'UN', FALSE, NULL, NULL,  2.20, 48, 1, 3, 'LIMPA', NULL),
    ('Creme dental 90g',         'Higiene', 'UN', FALSE, NULL, NULL,  4.50, 24, 1, 2, 'LIMPA', NULL);

-- hortifruti a granel fica sem código de barras; os demais recebem um
-- EAN-13 fictício com prefixo 789 (Brasil)
-- COLLATE "C": a ordem dos nomes define o id de cada produto, e o
-- sorteio da carga depende desses ids. Sem fixar a ordenação, um banco
-- criado com ordenação em português (pt_BR, padrão no macOS) põe "Água"
-- e "Óleo" no começo da lista em vez do fim, os ids mudam e a carga gera
-- outros dados (233.276 saídas em vez de 233.884). Com "C", a carga é
-- idêntica em qualquer máquina.
INSERT INTO produto (nome, codigo_barras, perecivel, estoque_minimo, id_categoria, id_unidade)
SELECT pb.nome,
       CASE WHEN pb.forn = 'HORTI' THEN NULL
            ELSE '789' || lpad((1000000 + row_number() OVER (ORDER BY pb.nome COLLATE "C") * 7919)::text, 10, '0') END,
       pb.perecivel,
       round(pb.q_lote * 0.2, CASE WHEN pb.sigla = 'UN' THEN 0 ELSE 1 END),
       c.id_categoria, u.id_unidade
FROM produto_base pb
JOIN categoria c ON c.nome = pb.categoria
JOIN unidade_medida u ON u.sigla = pb.sigla
ORDER BY pb.nome COLLATE "C";

-- ---------------------------------------------------------------------
-- Fornecedores e agenda de visitas
-- ---------------------------------------------------------------------
-- parâmetros de geração das entradas de cada fornecedor:
--   intervalo  dias entre duas entregas
--   k          quantos produtos diferentes vêm em cada entrega
--   janela     dias em que um lote não perecível costuma ser vendido
CREATE TEMP TABLE fornecedor_base (
    cod text, nome text, cnpj char(14), telefone text, email text,
    segmento text, intervalo numeric, k int, janela int, dias int[]
);
INSERT INTO fornecedor_base VALUES
    ('HORTI', 'Hortifruti Serra Verde',             '11222333000101', '3232151001', 'pedidos@serraverde.com.br',     'hortifruti', 3.5,  8, NULL, '{3,6}'),
    ('LATIC', 'Laticínios Vale do Paraibuna',       '22333444000102', '3232152002', 'vendas@valeparaibuna.com.br',   'laticínios', 7,    4, NULL, '{4}'),
    ('PADAR', 'Padaria Pão de Minas',               '33444555000103', '3232153003', 'contato@paodeminas.com.br',     'padaria',    3.5,  3, NULL, '{2,5}'),
    ('DISTR', 'Distribuidora Mineira de Alimentos', '44555666000104', '3232154004', 'comercial@dmalimentos.com.br',  'mercearia',  14,   9, 42,   '{2}'),
    ('BEBID', 'Bebidas Zona da Mata',               '55666777000105', '3232155005', 'pedidos@bebidaszm.com.br',      'bebidas',    14,   4, 21,   '{5}'),
    ('LIMPA', 'Limpa Bem Distribuidora',            '66777888000106', '3232156006', NULL,                            'limpeza',    28,   5, 50,   '{3}'),
    ('ATACA', 'Atacadão Central',                   '77888999000107', '3232157007', 'atendimento@atacadaocentral.com.br', 'atacado', 30, 2, 60, '{}');

INSERT INTO fornecedor (nome, cnpj, telefone, email, segmento)
SELECT nome, cnpj, telefone, email, segmento FROM fornecedor_base ORDER BY cod;

INSERT INTO agenda_visita (id_fornecedor, dia_semana, horario)
SELECT f.id_fornecedor, d, CASE WHEN fb.cod = 'PADAR' THEN TIME '06:30' ELSE TIME '08:00' END
FROM fornecedor_base fb
JOIN fornecedor f ON f.cnpj = fb.cnpj
CROSS JOIN LATERAL unnest(fb.dias) AS d;

-- ---------------------------------------------------------------------
-- Vínculo fornecedor-produto (RN09)
--   * cada produto é vinculado ao fornecedor que o entrega;
--   * o Atacadão Central é autorizado a entregar todos os produtos
--     perecíveis (fornecedor de reserva), além dos itens que entrega
--     de fato.
-- tmp_entrega guarda só os pares que geram lotes nesta carga.
-- ---------------------------------------------------------------------
CREATE TEMP TABLE tmp_entrega AS
SELECT f.id_fornecedor, p.id_produto, pb.*
FROM produto_base pb
JOIN produto p ON p.nome = pb.nome
JOIN fornecedor_base fb ON fb.cod = pb.forn
JOIN fornecedor f ON f.cnpj = fb.cnpj;

-- o Atacadão também entrega arroz e óleo
INSERT INTO tmp_entrega
SELECT f.id_fornecedor, p.id_produto, pb.*
FROM produto_base pb
JOIN produto p ON p.nome = pb.nome
JOIN fornecedor f ON f.cnpj = '77888999000107'
WHERE pb.nome IN ('Arroz tipo 1 5kg', 'Óleo de soja 900ml');

INSERT INTO fornecedor_produto (id_fornecedor, id_produto, custo_referencia)
SELECT id_fornecedor, id_produto, custo FROM tmp_entrega
UNION
SELECT f.id_fornecedor, p.id_produto, round(pb.custo * 1.08, 2)
FROM produto_base pb
JOIN produto p ON p.nome = pb.nome
JOIN fornecedor f ON f.cnpj = '77888999000107'
WHERE pb.perecivel
  AND NOT EXISTS (SELECT 1 FROM tmp_entrega t
                  WHERE t.id_fornecedor = f.id_fornecedor AND t.id_produto = p.id_produto);

-- o produto SEM_LOTE fica autorizado, mas nunca é entregue
DELETE FROM tmp_entrega WHERE marca = 'SEM_LOTE';

-- =====================================================================
-- 2. MOVIMENTAÇÃO GERADA
-- =====================================================================

-- ---------------------------------------------------------------------
-- Entradas: uma a cada "intervalo" dias por fornecedor, com 0 ou 1 dia
-- de variação; a Padaria entrega sem nota fiscal
-- ---------------------------------------------------------------------
INSERT INTO entrada (data_entrada, numero_nota, id_fornecedor, id_funcionario)
SELECT pa.d0 + (g * fb.intervalo)::int + (random() < 0.3)::int,
       CASE WHEN fb.cod = 'PADAR' THEN NULL
            ELSE fb.cod || '-' || lpad((1000 + g)::text, 6, '0') END,
       f.id_fornecedor,
       CASE WHEN random() < 0.7 THEN 1 ELSE 2 + floor(random() * 3)::int END
FROM fornecedor_base fb
JOIN fornecedor f ON f.cnpj = fb.cnpj
CROSS JOIN param pa
CROSS JOIN LATERAL generate_series(0, floor(729 / fb.intervalo)::int) AS g
WHERE pa.d0 + (g * fb.intervalo)::int + 1 <= pa.d1
ORDER BY 1, 3;

-- ---------------------------------------------------------------------
-- Lotes: cada entrada traz k produtos sorteados entre os que o
-- fornecedor entrega. Regras aplicadas:
--   * RN07: perecível tem validade de val_min a val_max dias depois do
--     registro (sempre posterior à data de registro);
--   * R16: quantidade inteira para unidade que não permite fração;
--   * custo com reajuste de cerca de 8% ao ano e variação de +-5%;
--   * produto FALTA deixa de ser entregue nos últimos 45 dias;
--   * produto ENCALHADO recebe um único lote, na primeira entrega.
-- ---------------------------------------------------------------------
INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT x.q, x.q, x.custo, x.validade, x.data_entrada, x.id_entrada, x.id_fornecedor, x.id_produto
FROM (
    SELECT e.id_entrada, e.id_fornecedor, e.data_entrada, t.id_produto,
           CASE WHEN t.sigla = 'UN' THEN round(pa.fator * t.q_lote * (0.8 + random() * 0.4)::numeric)
                ELSE round(pa.fator * t.q_lote * (0.8 + random() * 0.4)::numeric * 2) / 2 END AS q,
           round(t.custo * (1 + 0.08 * (e.data_entrada - pa.d0) / 365.0)
                 * (0.95 + random() * 0.10)::numeric, 2) AS custo,
           CASE WHEN t.val_min IS NULL THEN NULL
                ELSE e.data_entrada + t.val_min + floor(random() * (t.val_max - t.val_min + 1))::int
           END AS validade
    FROM entrada e
    CROSS JOIN param pa
    JOIN fornecedor f ON f.id_fornecedor = e.id_fornecedor
    JOIN fornecedor_base fb ON fb.cnpj = f.cnpj
    CROSS JOIN LATERAL (
        SELECT te.*
        FROM tmp_entrega te
        WHERE te.id_fornecedor = e.id_fornecedor
          AND te.marca IS DISTINCT FROM 'ENCALHADO'
          AND NOT (COALESCE(te.marca, '') = 'FALTA' AND e.data_entrada > pa.d1 - 45)
        ORDER BY random() + e.id_entrada * 0   -- sorteio refeito para cada entrada
        LIMIT fb.k
    ) AS t
) AS x
WHERE x.q > 0
ORDER BY x.data_entrada, x.id_entrada, x.id_produto;

INSERT INTO lote (quantidade_inicial, quantidade_atual, custo_unitario,
                  data_validade, data_registro, id_entrada, id_fornecedor, id_produto)
SELECT t.q_lote, t.q_lote, t.custo, e.data_entrada + t.val_max, e.data_entrada,
       e.id_entrada, e.id_fornecedor, t.id_produto
FROM tmp_entrega t
JOIN LATERAL (SELECT * FROM entrada e WHERE e.id_fornecedor = t.id_fornecedor
              ORDER BY e.data_entrada LIMIT 1) AS e ON TRUE
WHERE t.marca = 'ENCALHADO';

-- ---------------------------------------------------------------------
-- Saídas candidatas de cada lote
--   * número de saídas proporcional à quantidade do lote; parte dos
--     lotes esgota e parte sobra (perecíveis sobram com mais
--     frequência; não perecíveis quase sempre esgotam);
--   * datas entre o registro e o fim da janela de venda: a validade
--     (perecível) ou a janela do fornecedor (não perecível), sempre até
--     ontem; assim nenhuma saída comum ocorre com o lote vencido (RN08);
--   * motivo: VENDA 78%, FIADO 15%, CONSUMO 4%, PERDA 3%.
-- ---------------------------------------------------------------------
CREATE TEMP TABLE tmp_lote AS
SELECT l.id_lote, l.quantidade_inicial AS q, l.data_registro AS ini,
       l.data_validade, t.sigla, t.v_min, t.v_max, t.marca, t.perecivel,
       LEAST(COALESCE(CASE WHEN t.perecivel THEN l.data_validade END,
                      l.data_registro + fb.janela),
             COALESCE(l.data_validade, pa.d1), pa.d1) AS fim,
       LEAST(COALESCE(CASE WHEN t.perecivel THEN l.data_validade END,
                      l.data_registro + fb.janela),
             COALESCE(l.data_validade, pa.d1)) AS fim_previsto
FROM lote l
CROSS JOIN param pa
JOIN tmp_entrega t ON t.id_fornecedor = l.id_fornecedor AND t.id_produto = l.id_produto
JOIN fornecedor f ON f.id_fornecedor = l.id_fornecedor
JOIN fornecedor_base fb ON fb.cnpj = f.cnpj;

CREATE TEMP TABLE tmp_saida AS
SELECT c.id_lote, c.data_hora, c.quantidade, c.motivo, c.id_funcionario,
       sum(c.quantidade) OVER (PARTITION BY c.id_lote ORDER BY c.data_hora, c.n) AS acumulado,
       c.q
FROM (
    SELECT tl.id_lote, tl.q, tl.n,
           date_trunc('second', (tl.ini + floor(random() * (tl.fim - tl.ini + 1))::int)
               + TIME '07:00' + random() * INTERVAL '13 hours') AS data_hora,
           CASE WHEN tl.sigla = 'UN'
                THEN floor(tl.v_min + random()::numeric * (tl.v_max - tl.v_min + 1))
                ELSE round(tl.v_min + random()::numeric * (tl.v_max - tl.v_min), 3) END AS quantidade,
           CASE WHEN r < 0.78 THEN 'VENDA' WHEN r < 0.93 THEN 'FIADO'
                WHEN r < 0.97 THEN 'CONSUMO' ELSE 'PERDA' END AS motivo,
           1 + floor(random() * 4)::int AS id_funcionario
    FROM (SELECT tl.*, n, random() AS r
    FROM tmp_lote tl
    CROSS JOIN LATERAL generate_series(1,
        CASE WHEN tl.marca = 'ENCALHADO' THEN 0
             ELSE ceil(tl.q / ((tl.v_min + tl.v_max) / 2.0)
                       * CASE WHEN tl.marca = 'FALTA' THEN 2.5
                              WHEN tl.perecivel THEN 0.55 + random() * 0.7
                              ELSE 0.9 + random() * 0.4 END
                       * (tl.fim - tl.ini + 1) / (tl.fim_previsto - tl.ini + 1.0))::int
        END) AS n
    ) AS tl
) AS c;

-- RN01: a soma das saídas de um lote não passa da quantidade inicial
DELETE FROM tmp_saida WHERE acumulado > q;

-- RN08: lote vencido com sobra é descartado (85% dos casos), entre 1 e
-- 3 dias depois do vencimento; os outros 15% ficam com saldo de lote
-- vencido na prateleira, como acontece na prática
INSERT INTO tmp_saida (id_lote, data_hora, quantidade, motivo, id_funcionario)
SELECT tl.id_lote,
       (tl.data_validade + 1 + floor(random() * 3)::int) + TIME '19:30',
       tl.q - COALESCE(s.total, 0), 'DESCARTE', 1 + floor(random() * 4)::int
FROM tmp_lote tl
CROSS JOIN param pa
LEFT JOIN (SELECT id_lote, sum(quantidade) AS total FROM tmp_saida GROUP BY id_lote) AS s
       ON s.id_lote = tl.id_lote
WHERE tl.data_validade + 3 <= pa.d1
  AND tl.q - COALESCE(s.total, 0) > 0
  AND random() < 0.85;

-- ---------------------------------------------------------------------
-- Caderneta
-- ---------------------------------------------------------------------
-- peso de cada cliente no sorteio das compras fiado (uns compram mais)
CREATE TEMP TABLE tmp_cliente AS
SELECT id_pessoa, data_cadastro, 0.2 + random() * 2.8 AS peso
FROM cliente WHERE ativo;

-- saldo anterior trazido da caderneta de papel, para 15 clientes
-- cadastrados antes do período (débitos sem saídas ligadas)
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao, id_cliente, id_funcionario)
SELECT 'DEBITO', pa.d0 + TIME '08:00', round((20 + random() * 180)::numeric, 2),
       'Saldo anterior da caderneta de papel', c.id_pessoa, 1
FROM cliente c CROSS JOIN param pa
WHERE c.data_cadastro < pa.d0
ORDER BY c.id_pessoa
LIMIT 15;

-- débito isolado acima do limite de crédito do cliente: a RN06 só
-- emite alerta, não bloqueia
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao, id_cliente, id_funcionario)
SELECT 'DEBITO', pa.d0 + 40 + TIME '10:15', c.limite_credito + 85.40,
       'Compra para festa de aniversário', c.id_pessoa, 1
FROM cliente c CROSS JOIN param pa
WHERE c.ativo AND c.data_cadastro < pa.d0
ORDER BY c.limite_credito, c.id_pessoa
LIMIT 1;

-- compra fiado: as saídas FIADO da mesma hora formam uma compra de um
-- único cliente, sorteado entre os ativos já cadastrados naquela data
CREATE TEMP TABLE tmp_compra AS
SELECT h.hora, cl.id_pessoa AS id_cliente
FROM (SELECT DISTINCT date_trunc('hour', data_hora) AS hora
      FROM tmp_saida WHERE motivo = 'FIADO') AS h
CROSS JOIN LATERAL (
    SELECT tc.id_pessoa FROM tmp_cliente tc
    WHERE tc.data_cadastro <= h.hora::date
    ORDER BY -ln(1 - random()) / tc.peso + extract(epoch FROM h.hora) * 0
    LIMIT 1
) AS cl;

-- um débito por compra; o valor é a soma de quantidade x preço de
-- venda (custo do lote + 40% de margem)
INSERT INTO movimento_caderneta (tipo, data_hora, valor, descricao, id_cliente, id_funcionario)
SELECT 'DEBITO', max(s.data_hora),
       round(sum(s.quantidade * round(l.custo_unitario * 1.4, 2)), 2),
       CASE WHEN count(*) > 3 THEN 'Compra do mês' END,
       c.id_cliente, (array_agg(s.id_funcionario ORDER BY s.data_hora))[1]
FROM tmp_saida s
JOIN lote l ON l.id_lote = s.id_lote
JOIN tmp_compra c ON c.hora = date_trunc('hour', s.data_hora)
WHERE s.motivo = 'FIADO'
GROUP BY c.id_cliente, c.hora
ORDER BY max(s.data_hora);

-- ---------------------------------------------------------------------
-- Saídas definitivas, em ordem cronológica; a saída FIADO aponta para
-- o débito da sua compra (R13)
-- ---------------------------------------------------------------------
INSERT INTO saida (data_hora, quantidade, motivo, id_lote, id_funcionario, id_debito)
SELECT s.data_hora, s.quantidade, s.motivo, s.id_lote, s.id_funcionario, m.id_movimento
FROM tmp_saida s
LEFT JOIN tmp_compra c
       ON s.motivo = 'FIADO' AND c.hora = date_trunc('hour', s.data_hora)
LEFT JOIN movimento_caderneta m
       ON m.id_cliente = c.id_cliente AND m.tipo = 'DEBITO'
      AND date_trunc('hour', m.data_hora) = c.hora
      AND m.descricao IS DISTINCT FROM 'Saldo anterior da caderneta de papel'
      AND m.descricao IS DISTINCT FROM 'Compra para festa de aniversário'
ORDER BY s.data_hora;

-- RN01 / RN08: quantidade atual = quantidade inicial - saídas do lote
-- (na E6 essa baixa passa a ser feita pelo gatilho de saida)
UPDATE lote l
SET quantidade_atual = l.quantidade_inicial - s.total
FROM (SELECT id_lote, sum(quantidade) AS total FROM saida GROUP BY id_lote) AS s
WHERE s.id_lote = l.id_lote;

-- ---------------------------------------------------------------------
-- Pagamentos: a cada mês, entre os dias 5 e 10, o cliente com dívida
-- paga parte ou todo o saldo devedor (85% de chance). O valor nunca
-- passa do saldo devedor naquele instante (RN05).
-- ---------------------------------------------------------------------
DO $$
DECLARE
    c       RECORD;
    m       INT;
    dt      TIMESTAMP;
    saldo   NUMERIC;
    v       NUMERIC;
    formas  TEXT[] := ARRAY['DINHEIRO', 'PIX', 'DEBITO', 'CREDITO'];
    d0      DATE := (SELECT d0 FROM param);
    d1      DATE := (SELECT d1 FROM param);
BEGIN
    FOR c IN SELECT id_pessoa FROM cliente ORDER BY id_pessoa LOOP
        FOR m IN 1..24 LOOP
            dt := (date_trunc('month', d0) + make_interval(months => m))::date
                  + 4 + floor(random() * 6)::int
                  + TIME '09:00' + date_trunc('second', random() * INTERVAL '9 hours');
            EXIT WHEN dt::date > d1;
            SELECT COALESCE(sum(CASE WHEN tipo = 'DEBITO' THEN valor ELSE -valor END), 0)
              INTO saldo
              FROM movimento_caderneta
             WHERE id_cliente = c.id_pessoa AND data_hora <= dt;
            IF saldo > 0 AND random() < 0.85 THEN
                IF random() < 0.5 THEN
                    v := saldo;                                  -- quita a dívida
                ELSE
                    v := round(saldo * (0.4 + random() * 0.5)::numeric, 2);
                END IF;
                IF v > 0 THEN
                    INSERT INTO movimento_caderneta
                        (tipo, data_hora, valor, forma_pagamento, id_cliente, id_funcionario)
                    VALUES ('PAGAMENTO', dt, v, formas[1 + floor(random() * 4)::int],
                            c.id_pessoa, CASE WHEN random() < 0.6 THEN 1
                                              ELSE 2 + floor(random() * 3)::int END);
                END IF;
            END IF;
        END LOOP;
    END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- Conferências de prateleira: uma a cada 20 dias, às 20h (depois do
-- fechamento); a cada três, uma é GERAL (todos os produtos com lote) e
-- as outras são de um único PRODUTO.
-- RN02: saldo esperado = soma das quantidades atuais dos lotes do
-- produto naquele instante (quantidade inicial menos as saídas
-- anteriores à conferência).
-- RN03: 20% dos itens têm divergência, sempre com justificativa.
-- ---------------------------------------------------------------------
INSERT INTO conferencia (data_hora, tipo, id_funcionario)
SELECT (pa.d0 + 25 + 20 * i) + TIME '20:00',
       CASE WHEN i % 3 = 0 THEN 'GERAL' ELSE 'PRODUTO' END,
       CASE WHEN i % 2 = 0 THEN 1 ELSE 2 + i % 3 END
FROM param pa CROSS JOIN generate_series(0, 35) AS i
ORDER BY i;

CREATE TEMP TABLE tmp_conf_produto AS
SELECT cf.id_conferencia, cf.data_hora, p.id_produto, u.sigla
FROM conferencia cf
JOIN produto p ON TRUE
JOIN unidade_medida u ON u.id_unidade = p.id_unidade
WHERE cf.tipo = 'GERAL'
  AND EXISTS (SELECT 1 FROM lote l WHERE l.id_produto = p.id_produto
              AND l.data_registro <= cf.data_hora::date)
UNION ALL
SELECT cf.id_conferencia, cf.data_hora, pr.id_produto, pr.sigla
FROM conferencia cf
CROSS JOIN LATERAL (
    SELECT p.id_produto, u.sigla
    FROM produto p
    JOIN unidade_medida u ON u.id_unidade = p.id_unidade
    WHERE EXISTS (SELECT 1 FROM lote l WHERE l.id_produto = p.id_produto
                  AND l.data_registro <= cf.data_hora::date)
    ORDER BY random() + cf.id_conferencia * 0
    LIMIT 1
) AS pr
WHERE cf.tipo = 'PRODUTO';

-- saldo esperado = quantidade inicial dos lotes já registrados menos as
-- saídas desses lotes anteriores à conferência
CREATE TEMP TABLE tmp_item AS
SELECT x.id_conferencia, x.id_produto, x.sigla,
       COALESCE(ent.total, 0) - COALESCE(sai.total, 0) AS saldo_esperado
FROM tmp_conf_produto x
LEFT JOIN LATERAL (
    SELECT sum(l.quantidade_inicial) AS total FROM lote l
    WHERE l.id_produto = x.id_produto AND l.data_registro <= x.data_hora::date
) AS ent ON TRUE
LEFT JOIN (
    SELECT x2.id_conferencia, x2.id_produto, sum(sd.quantidade) AS total
    FROM tmp_conf_produto x2
    JOIN lote l ON l.id_produto = x2.id_produto
    JOIN saida sd ON sd.id_lote = l.id_lote AND sd.data_hora < x2.data_hora
    GROUP BY x2.id_conferencia, x2.id_produto
) AS sai ON sai.id_conferencia = x.id_conferencia AND sai.id_produto = x.id_produto;

INSERT INTO item_conferencia (id_conferencia, id_produto, saldo_esperado,
                              quantidade_contada, justificativa)
SELECT id_conferencia, id_produto, saldo_esperado,
       contada,
       CASE WHEN contada <> saldo_esperado
            THEN (ARRAY['Avaria encontrada na prateleira', 'Perda não registrada no sistema',
                        'Erro de pesagem na venda', 'Produto vencido retirado sem registro',
                        'Suspeita de furto'])[1 + floor(random() * 5)::int]
       END
FROM (
    SELECT t.*,
           CASE WHEN t.saldo_esperado > 0 AND random() < 0.2 THEN
                CASE WHEN t.sigla = 'UN'
                     THEN GREATEST(t.saldo_esperado - (1 + floor(random() * 2))::numeric, 0)
                     ELSE GREATEST(round(t.saldo_esperado - (0.1 + random() * 0.9)::numeric, 3), 0) END
                ELSE t.saldo_esperado END AS contada
    FROM tmp_item t
) AS y
ORDER BY id_conferencia, id_produto;

-- ---------------------------------------------------------------------
-- Modelos de pedido recorrente do hortifruti (RN10: só verduras)
-- ---------------------------------------------------------------------
INSERT INTO modelo_pedido (descricao, dia_semana, id_fornecedor)
SELECT m.descricao, m.dia, f.id_fornecedor
FROM (VALUES ('Verduras da terça-feira', 3), ('Verduras da sexta-feira', 6)) AS m(descricao, dia)
JOIN fornecedor f ON f.cnpj = '11222333000101';

INSERT INTO item_modelo_pedido (id_modelo, id_produto, quantidade_padrao)
SELECT mp.id_modelo, p.id_produto,
       CASE WHEN mp.dia_semana = 6 THEN pb.q_lote + 10 ELSE pb.q_lote END
FROM modelo_pedido mp
JOIN produto p ON TRUE
JOIN categoria c ON c.id_categoria = p.id_categoria AND c.nome = 'Verduras'
JOIN produto_base pb ON pb.nome = p.nome
WHERE NOT (mp.dia_semana = 3 AND p.nome = 'Espinafre (maço)');

-- =====================================================================
-- 3. ESTATÍSTICAS
-- =====================================================================
-- O otimizador escolhe o plano de execução (Seq Scan, Index Scan,
-- tipo de junção) a partir de estatísticas guardadas em pg_class e
-- pg_statistic: número de linhas e páginas, valores mais comuns e
-- histogramas de cada coluna. Essas estatísticas só são atualizadas
-- pelo ANALYZE (ou pelo autovacuum, que roda de forma assíncrona).
-- Logo depois de uma carga em massa elas ainda descrevem tabelas
-- vazias; um EXPLAIN ANALYZE nesse estado mede um plano escolhido com
-- estimativas erradas. Por isso o ANALYZE é executado antes dos
-- experimentos de desempenho da seção 8.
ANALYZE;

-- resumo da carga
SELECT 'pessoa' AS tabela, count(*) AS linhas FROM pessoa
UNION ALL SELECT 'cliente', count(*) FROM cliente
UNION ALL SELECT 'funcionario', count(*) FROM funcionario
UNION ALL SELECT 'categoria', count(*) FROM categoria
UNION ALL SELECT 'unidade_medida', count(*) FROM unidade_medida
UNION ALL SELECT 'produto', count(*) FROM produto
UNION ALL SELECT 'fornecedor', count(*) FROM fornecedor
UNION ALL SELECT 'agenda_visita', count(*) FROM agenda_visita
UNION ALL SELECT 'fornecedor_produto', count(*) FROM fornecedor_produto
UNION ALL SELECT 'entrada', count(*) FROM entrada
UNION ALL SELECT 'lote', count(*) FROM lote
UNION ALL SELECT 'saida', count(*) FROM saida
UNION ALL SELECT 'movimento_caderneta', count(*) FROM movimento_caderneta
UNION ALL SELECT 'conferencia', count(*) FROM conferencia
UNION ALL SELECT 'item_conferencia', count(*) FROM item_conferencia
UNION ALL SELECT 'modelo_pedido', count(*) FROM modelo_pedido
UNION ALL SELECT 'item_modelo_pedido', count(*) FROM item_modelo_pedido;
