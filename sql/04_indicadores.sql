-- 04_indicadores.sql
-- Indicadores de gestão de estoque da Casa Aurora.
--
-- As consultas do 03 respondem perguntas do dia a dia (o que repor, o que sumiu).
-- Este script olha para o estoque como dinheiro e como tempo:
--   1. valor do estoque por categoria
--   2. curva ABC
--   3. giro de estoque e dias de estoque
--   4. cobertura em dias
--   5. ponto de pedido comparado com o estoque mínimo cadastrado
--
-- Período analisado: setembro a novembro de 2026 (91 dias).
-- Como demanda considero só as saídas de venda (tipo 2). Perda, transporte e
-- degustação também tiram do estoque, mas não são procura do cliente.

USE casa_aurora;

SET @inicio = '2026-09-01';
SET @fim    = '2026-11-30';
SET @dias_periodo = DATEDIFF(@fim, @inicio) + 1;


-- -------------------------------------------------------------------
-- 1. Valor do estoque por categoria
-- Saldo de cada produto vezes o custo unitário, somado por categoria.
-- Mostra onde está o dinheiro parado da loja.
-- -------------------------------------------------------------------
WITH saldo AS (
    SELECT p.id_produto, p.categoria, p.custo_unitario,
           COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo_atual
    FROM produto p
    LEFT JOIN movimentacao m      ON m.id_produto = p.id_produto AND m.data_movimentacao <= @fim
    LEFT JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
    GROUP BY p.id_produto, p.categoria, p.custo_unitario
)
SELECT categoria,
       COUNT(*)                                   AS produtos,
       SUM(saldo_atual)                           AS unidades_em_estoque,
       SUM(saldo_atual * custo_unitario)          AS valor_estoque,
       ROUND(100 * SUM(saldo_atual * custo_unitario)
             / SUM(SUM(saldo_atual * custo_unitario)) OVER (), 1) AS pct_do_valor
FROM saldo
GROUP BY categoria
ORDER BY valor_estoque DESC;


-- -------------------------------------------------------------------
-- 2. Curva ABC
-- Classifica os produtos pelo valor vendido no período (quantidade x custo).
-- Ordeno do maior para o menor e calculo o percentual acumulado com SUM() OVER:
--   A = produtos que juntos somam até 80% do valor (os que mais importam)
--   B = os próximos, até 95%
--   C = o resto
-- Produto A merece contagem mais frequente e cuidado maior com ruptura.
-- -------------------------------------------------------------------
WITH vendas AS (
    SELECT p.id_produto, p.sku, p.nome,
           COALESCE(SUM(m.quantidade), 0)                    AS qtd_vendida,
           COALESCE(SUM(m.quantidade), 0) * p.custo_unitario AS valor_vendido
    FROM produto p
    LEFT JOIN movimentacao m ON m.id_produto = p.id_produto
                            AND m.id_tipo = 2
                            AND m.data_movimentacao BETWEEN @inicio AND @fim
    GROUP BY p.id_produto, p.sku, p.nome, p.custo_unitario
),
acumulado AS (
    SELECT v.*,
           100 * SUM(valor_vendido) OVER (ORDER BY valor_vendido DESC, sku
                                          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
               / SUM(valor_vendido) OVER () AS pct_acumulado
    FROM vendas v
)
SELECT sku, nome, qtd_vendida, valor_vendido,
       ROUND(pct_acumulado, 1) AS pct_acumulado,
       CASE
           WHEN pct_acumulado - 100 * valor_vendido / SUM(valor_vendido) OVER () < 80 THEN 'A'
           WHEN pct_acumulado - 100 * valor_vendido / SUM(valor_vendido) OVER () < 95 THEN 'B'
           ELSE 'C'
       END AS classe
FROM acumulado
ORDER BY valor_vendido DESC, sku;
-- Obs.: a classe usa o percentual acumulado ANTES do produto. Assim o produto que
-- "cruza" a linha dos 80% ainda entra na classe A, que é a convenção mais comum.


-- 2b. Resumo da curva: quantos produtos e quanto do valor ficou em cada classe.
WITH vendas AS (
    SELECT p.id_produto, p.sku,
           COALESCE(SUM(m.quantidade), 0) * p.custo_unitario AS valor_vendido
    FROM produto p
    LEFT JOIN movimentacao m ON m.id_produto = p.id_produto
                            AND m.id_tipo = 2
                            AND m.data_movimentacao BETWEEN @inicio AND @fim
    GROUP BY p.id_produto, p.sku, p.custo_unitario
),
classificado AS (
    SELECT v.*,
           CASE
               WHEN 100 * (SUM(valor_vendido) OVER (ORDER BY valor_vendido DESC, sku
                                                    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                           - valor_vendido) / SUM(valor_vendido) OVER () < 80 THEN 'A'
               WHEN 100 * (SUM(valor_vendido) OVER (ORDER BY valor_vendido DESC, sku
                                                    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                           - valor_vendido) / SUM(valor_vendido) OVER () < 95 THEN 'B'
               ELSE 'C'
           END AS classe
    FROM vendas v
)
SELECT classe,
       COUNT(*) AS produtos,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                     AS pct_produtos,
       SUM(valor_vendido)                                                   AS valor_vendido,
       ROUND(100 * SUM(valor_vendido) / SUM(SUM(valor_vendido)) OVER (), 1) AS pct_valor
FROM classificado
GROUP BY classe
ORDER BY classe;


-- -------------------------------------------------------------------
-- 3. Giro de estoque e dias de estoque
-- Giro = quantidade vendida no período / estoque médio.
-- Estoque médio = média dos saldos no fim de cada mês (30/09, 31/10 e 30/11).
-- Dias de estoque = dias do período / giro, ou seja, quantos dias em média
-- uma unidade fica parada até ser vendida.
-- Giro baixo = produto que vende pouco perto do que a loja mantém guardado.
-- -------------------------------------------------------------------
WITH fechamentos AS (
    SELECT '2026-09-30' AS data_fechamento UNION ALL
    SELECT '2026-10-31' UNION ALL
    SELECT '2026-11-30'
),
saldo_mes AS (
    SELECT p.id_produto, f.data_fechamento,
           COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo
    FROM produto p
    CROSS JOIN fechamentos f
    LEFT JOIN movimentacao m      ON m.id_produto = p.id_produto AND m.data_movimentacao <= f.data_fechamento
    LEFT JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
    GROUP BY p.id_produto, f.data_fechamento
),
estoque_medio AS (
    SELECT id_produto, AVG(saldo) AS estoque_medio
    FROM saldo_mes
    GROUP BY id_produto
),
vendas AS (
    SELECT id_produto, SUM(quantidade) AS qtd_vendida
    FROM movimentacao
    WHERE id_tipo = 2 AND data_movimentacao BETWEEN @inicio AND @fim
    GROUP BY id_produto
)
SELECT p.sku, p.nome,
       COALESCE(v.qtd_vendida, 0)       AS qtd_vendida,
       ROUND(e.estoque_medio, 1)        AS estoque_medio,
       ROUND(COALESCE(v.qtd_vendida, 0) / NULLIF(e.estoque_medio, 0), 2) AS giro,
       ROUND(@dias_periodo / NULLIF(COALESCE(v.qtd_vendida, 0) / NULLIF(e.estoque_medio, 0), 0)) AS dias_de_estoque
FROM produto p
JOIN estoque_medio e ON e.id_produto = p.id_produto
LEFT JOIN vendas v   ON v.id_produto = p.id_produto
ORDER BY giro DESC, p.sku;


-- -------------------------------------------------------------------
-- 4. Cobertura em dias
-- Quantos dias o saldo atual dura se as vendas continuarem no mesmo ritmo
-- da média diária do período. Cobertura baixa = risco de faltar.
-- Produto sem venda fica com cobertura NULL (não dá para dividir por zero).
-- -------------------------------------------------------------------
WITH saldo AS (
    SELECT p.id_produto, COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo_atual
    FROM produto p
    LEFT JOIN movimentacao m      ON m.id_produto = p.id_produto AND m.data_movimentacao <= @fim
    LEFT JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
    GROUP BY p.id_produto
),
demanda AS (
    SELECT id_produto, SUM(quantidade) / @dias_periodo AS media_diaria
    FROM movimentacao
    WHERE id_tipo = 2 AND data_movimentacao BETWEEN @inicio AND @fim
    GROUP BY id_produto
)
SELECT p.sku, p.nome, s.saldo_atual,
       ROUND(d.media_diaria, 2)                              AS media_diaria_vendas,
       ROUND(s.saldo_atual / NULLIF(d.media_diaria, 0))      AS cobertura_dias
FROM produto p
JOIN saldo s        ON s.id_produto = p.id_produto
LEFT JOIN demanda d ON d.id_produto = p.id_produto
ORDER BY cobertura_dias IS NULL, cobertura_dias, p.sku;


-- -------------------------------------------------------------------
-- 5. Ponto de pedido
-- A Casa Aurora faz pedido aos fornecedores uma vez por mês. Então, no dia da compra,
-- o saldo precisa aguentar três coisas: o prazo do fornecedor, os 30 dias até a
-- próxima compra e alguns dias de segurança para uma venda acima do normal.
--   ponto de pedido = demanda diária x (prazo do fornecedor + 30 + dias de segurança)
-- Se o saldo está abaixo disso, entra no pedido deste mês.
-- Prazos fictícios: chá chega em 7 dias e acessório em 15. Segurança de 7 dias.
--
-- A consulta também compara o ponto calculado com o estoque_minimo do cadastro,
-- que hoje é um número fixo digitado por alguém. Quando os dois ficam muito
-- diferentes, o cadastro provavelmente precisa ser revisto.
-- -------------------------------------------------------------------
SET @dias_entre_compras = 30;
SET @dias_seguranca = 7;

WITH saldo AS (
    SELECT p.id_produto, COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo_atual
    FROM produto p
    LEFT JOIN movimentacao m      ON m.id_produto = p.id_produto AND m.data_movimentacao <= @fim
    LEFT JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
    GROUP BY p.id_produto
),
demanda AS (
    SELECT id_produto, SUM(quantidade) / @dias_periodo AS media_diaria
    FROM movimentacao
    WHERE id_tipo = 2 AND data_movimentacao BETWEEN @inicio AND @fim
    GROUP BY id_produto
),
calculo AS (
    SELECT p.sku, p.nome, p.estoque_minimo, s.saldo_atual,
           CEIL(COALESCE(d.media_diaria, 0)
                * (CASE p.categoria WHEN 'Chá' THEN 7 ELSE 15 END
                   + @dias_entre_compras + @dias_seguranca)) AS ponto_pedido
    FROM produto p
    JOIN saldo s        ON s.id_produto = p.id_produto
    LEFT JOIN demanda d ON d.id_produto = p.id_produto
)
SELECT sku, nome, saldo_atual, estoque_minimo, ponto_pedido,
       CASE
           WHEN saldo_atual < ponto_pedido          THEN 'Comprar neste mês'
           WHEN estoque_minimo > 2 * ponto_pedido   THEN 'Mínimo alto: revisar cadastro'
           WHEN estoque_minimo < ponto_pedido / 2   THEN 'Mínimo baixo: revisar cadastro'
           ELSE 'OK'
       END AS situacao
FROM calculo
ORDER BY FIELD(situacao, 'Comprar neste mês', 'Mínimo baixo: revisar cadastro',
               'Mínimo alto: revisar cadastro', 'OK'), sku;
