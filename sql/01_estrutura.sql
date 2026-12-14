-- 01_estrutura.sql
-- Cria o banco e as tabelas do controle de estoque da Casa Aurora (empresa fictícia).
--
-- A ideia principal: o saldo de cada produto não fica guardado em nenhuma coluna.
-- Toda entrada e saída vira uma linha na tabela movimentacao, e o saldo é calculado
-- somando essas linhas. Assim dá para saber de onde veio cada unidade e o saldo
-- nunca fica desatualizado por esquecimento de alguém.

DROP DATABASE IF EXISTS casa_aurora;
CREATE DATABASE casa_aurora CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE casa_aurora;

-- Cadastro dos produtos. estoque_minimo é a quantidade abaixo da qual precisa repor.
-- custo_unitario é quanto a loja paga por unidade. Ele é usado para dar valor ao estoque.
CREATE TABLE produto (
    id_produto      INT          NOT NULL AUTO_INCREMENT,
    sku             VARCHAR(20)  NOT NULL,
    nome            VARCHAR(100) NOT NULL,
    categoria       VARCHAR(30)  NOT NULL,
    unidade         VARCHAR(10)  NOT NULL,
    estoque_minimo  INT          NOT NULL DEFAULT 0,
    custo_unitario  DECIMAL(8,2) NOT NULL DEFAULT 0,
    data_cadastro   DATE         NOT NULL,
    PRIMARY KEY (id_produto),
    UNIQUE KEY uk_produto_sku (sku),
    CHECK (estoque_minimo >= 0),
    CHECK (custo_unitario >= 0)
);

-- Tipos de movimentação. O sinal define se o tipo soma (+1) ou subtrai (-1) do estoque.
-- Com isso o cálculo do saldo fica sempre igual: quantidade * sinal.
CREATE TABLE tipo_movimentacao (
    id_tipo    INT          NOT NULL,
    nome       VARCHAR(40)  NOT NULL,
    sinal      TINYINT      NOT NULL,
    descricao  VARCHAR(150) NULL,
    PRIMARY KEY (id_tipo),
    UNIQUE KEY uk_tipo_nome (nome),
    CHECK (sinal IN (1, -1))
);

-- Cada linha é um evento que mexeu no estoque. A quantidade é sempre positiva,
-- quem diz se entra ou sai é o tipo.
CREATE TABLE movimentacao (
    id_movimentacao    INT          NOT NULL AUTO_INCREMENT,
    id_produto         INT          NOT NULL,
    id_tipo            INT          NOT NULL,
    quantidade         INT          NOT NULL,
    data_movimentacao  DATE         NOT NULL,
    observacao         VARCHAR(150) NULL,
    PRIMARY KEY (id_movimentacao),
    CONSTRAINT fk_mov_produto FOREIGN KEY (id_produto) REFERENCES produto (id_produto),
    CONSTRAINT fk_mov_tipo    FOREIGN KEY (id_tipo)    REFERENCES tipo_movimentacao (id_tipo),
    CHECK (quantidade > 0)
);

-- Índice para as consultas que filtram por produto e data.
CREATE INDEX idx_mov_produto_data ON movimentacao (id_produto, data_movimentacao);

-- Resultado da contagem física (inventário). Serve para comparar com o saldo do sistema.
CREATE TABLE contagem_fisica (
    id_contagem         INT  NOT NULL AUTO_INCREMENT,
    id_produto          INT  NOT NULL,
    data_contagem       DATE NOT NULL,
    quantidade_contada  INT  NOT NULL,
    PRIMARY KEY (id_contagem),
    UNIQUE KEY uk_contagem_produto_data (id_produto, data_contagem),
    CONSTRAINT fk_contagem_produto FOREIGN KEY (id_produto) REFERENCES produto (id_produto),
    CHECK (quantidade_contada >= 0)
);


-- Views
-- Quase toda consulta precisava repetir o mesmo cálculo: juntar a movimentação com o tipo
-- e multiplicar a quantidade pelo sinal. As duas views abaixo fazem isso uma vez só.

-- vw_movimentacao: cada movimentação com a quantidade já com sinal e o valor em reais
-- (quantidade x custo unitário). Serve para saldo em qualquer data, perdas e vendas.
CREATE VIEW vw_movimentacao AS
SELECT
    m.id_movimentacao,
    m.id_produto,
    m.id_tipo,
    t.nome                         AS tipo,
    m.data_movimentacao,
    m.quantidade,
    m.quantidade * t.sinal         AS quantidade_com_sinal,
    m.quantidade * p.custo_unitario AS valor
FROM movimentacao m
JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
JOIN produto p           ON p.id_produto = m.id_produto;

-- vw_saldo: saldo de cada produto com tudo o que já foi lançado, e o valor desse saldo.
-- Produto sem movimentação aparece com saldo zero.
-- Para o saldo numa data do passado, use a vw_movimentacao filtrando a data.
CREATE VIEW vw_saldo AS
SELECT
    p.id_produto,
    p.sku,
    p.nome,
    p.categoria,
    p.estoque_minimo,
    p.custo_unitario,
    COALESCE(SUM(v.quantidade_com_sinal), 0)                    AS saldo,
    COALESCE(SUM(v.quantidade_com_sinal), 0) * p.custo_unitario AS valor_estoque
FROM produto p
LEFT JOIN vw_movimentacao v ON v.id_produto = p.id_produto
GROUP BY p.id_produto, p.sku, p.nome, p.categoria, p.estoque_minimo, p.custo_unitario;
