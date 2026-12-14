-- 03_consultas.sql
-- Consultas do controle de estoque da Casa Aurora.
--
-- Os dados são de setembro a novembro de 2026, então uso uma data de referência fixa
-- em vez de CURDATE(). Se usasse a data de hoje, os resultados mudariam a cada dia.
--
-- As consultas usam as views criadas no 01_estrutura.sql:
--   vw_movimentacao: cada movimentação com a quantidade com sinal e o valor em reais
--   vw_saldo: saldo e valor do estoque de cada produto

USE casa_aurora;

SET @data_referencia = '2026-11-30';


-- 1. Saldo por produto
-- O cálculo do saldo (quantidade x sinal) fica dentro da vw_saldo.
-- Produto sem nenhuma movimentação aparece com saldo zero.
SELECT sku, nome, categoria, saldo
FROM vw_saldo
ORDER BY sku;


-- 2. Produtos abaixo do estoque mínimo (lista de reposição)
-- A coluna repor_ate_minimo mostra quanto falta para voltar ao mínimo.
SELECT
    sku,
    nome,
    estoque_minimo,
    saldo,
    estoque_minimo - saldo AS repor_ate_minimo
FROM vw_saldo
WHERE saldo < estoque_minimo
ORDER BY repor_ate_minimo DESC;


-- 3. Perdas por período e produto, em unidades e em reais
-- O valor perdido é a quantidade vezes o custo unitário (já vem pronto da view).
-- Para olhar outro período é só trocar as duas datas abaixo.
SET @perda_inicio = '2026-09-01';
SET @perda_fim    = '2026-11-30';

SELECT
    p.sku,
    p.nome,
    COUNT(*)          AS qtd_registros,
    SUM(v.quantidade) AS unidades_perdidas,
    SUM(v.valor)      AS valor_perdido
FROM vw_movimentacao v
JOIN produto p ON p.id_produto = v.id_produto
WHERE v.tipo = 'Perda'
  AND v.data_movimentacao BETWEEN @perda_inicio AND @perda_fim
GROUP BY p.id_produto, p.sku, p.nome
ORDER BY valor_perdido DESC, unidades_perdidas DESC;

-- 3b. As mesmas perdas agrupadas por mês, para ver se aumentaram ou diminuíram.
SELECT
    DATE_FORMAT(data_movimentacao, '%Y-%m') AS mes,
    COUNT(*)        AS qtd_registros,
    SUM(quantidade) AS unidades_perdidas,
    SUM(valor)      AS valor_perdido
FROM vw_movimentacao
WHERE tipo = 'Perda'
  AND data_movimentacao BETWEEN @perda_inicio AND @perda_fim
GROUP BY mes
ORDER BY mes;


-- 4. Divergência entre contagem física e sistema, em unidades e em reais
-- Para cada contagem, calcula o saldo do sistema até a data da contagem e compara.
-- Diferença positiva = sobra (achou mais do que o sistema diz).
-- Diferença negativa = falta (achou menos).
-- Só aparecem os produtos em que a contagem não bateu.
WITH saldo_na_contagem AS (
    SELECT
        c.id_produto,
        c.data_contagem,
        c.quantidade_contada,
        COALESCE(SUM(v.quantidade_com_sinal), 0) AS saldo_sistema
    FROM contagem_fisica c
    LEFT JOIN vw_movimentacao v
           ON v.id_produto = c.id_produto
          AND v.data_movimentacao <= c.data_contagem
    GROUP BY c.id_contagem, c.id_produto, c.data_contagem, c.quantidade_contada
)
SELECT
    p.sku,
    p.nome,
    s.data_contagem,
    s.saldo_sistema,
    s.quantidade_contada,
    s.quantidade_contada - s.saldo_sistema                    AS diferenca,
    (s.quantidade_contada - s.saldo_sistema) * p.custo_unitario AS diferenca_em_reais
FROM saldo_na_contagem s
JOIN produto p ON p.id_produto = s.id_produto
WHERE s.quantidade_contada <> s.saldo_sistema
ORDER BY ABS(s.quantidade_contada - s.saldo_sistema) * p.custo_unitario DESC;

-- 4b. Resumo do inventário em reais.
-- Sobra e falta não se anulam na prática: a falta é mercadoria que sumiu, e a sobra
-- quase sempre é erro de lançamento. Por isso mostro as duas separadas e o resultado líquido.
WITH saldo_na_contagem AS (
    SELECT
        c.id_produto,
        c.quantidade_contada,
        COALESCE(SUM(v.quantidade_com_sinal), 0) AS saldo_sistema
    FROM contagem_fisica c
    LEFT JOIN vw_movimentacao v
           ON v.id_produto = c.id_produto
          AND v.data_movimentacao <= c.data_contagem
    GROUP BY c.id_contagem, c.id_produto, c.quantidade_contada
)
SELECT
    SUM(CASE WHEN s.quantidade_contada > s.saldo_sistema
             THEN (s.quantidade_contada - s.saldo_sistema) * p.custo_unitario ELSE 0 END) AS sobras_em_reais,
    SUM(CASE WHEN s.quantidade_contada < s.saldo_sistema
             THEN (s.quantidade_contada - s.saldo_sistema) * p.custo_unitario ELSE 0 END) AS faltas_em_reais,
    SUM((s.quantidade_contada - s.saldo_sistema) * p.custo_unitario)                       AS resultado_liquido
FROM saldo_na_contagem s
JOIN produto p ON p.id_produto = s.id_produto;


-- 5. Possível inversão de produtos
-- Quando um produto tem sobra e outro parecido tem falta da mesma quantidade,
-- é comum ter sido um erro de separação ou de bipagem: saiu um no lugar do outro.
-- A consulta junta a tabela de divergências com ela mesma e procura pares da mesma
-- categoria, contados no mesmo dia, em que a sobra de um é igual à falta do outro.
-- Não prova que houve inversão, só aponta o que vale a pena conferir primeiro.
WITH divergencia AS (
    SELECT
        c.id_produto,
        c.data_contagem,
        c.quantidade_contada - COALESCE(SUM(v.quantidade_com_sinal), 0) AS diferenca
    FROM contagem_fisica c
    LEFT JOIN vw_movimentacao v
           ON v.id_produto = c.id_produto
          AND v.data_movimentacao <= c.data_contagem
    GROUP BY c.id_contagem, c.id_produto, c.data_contagem, c.quantidade_contada
)
SELECT
    ps.sku       AS sku_sobra,
    ps.nome      AS produto_com_sobra,
    sobra.diferenca AS sobra,
    pf.sku       AS sku_falta,
    pf.nome      AS produto_com_falta,
    falta.diferenca AS falta,
    sobra.data_contagem
FROM divergencia sobra
JOIN divergencia falta
  ON falta.data_contagem = sobra.data_contagem
 AND falta.diferenca = -sobra.diferenca
JOIN produto ps ON ps.id_produto = sobra.id_produto
JOIN produto pf ON pf.id_produto = falta.id_produto
WHERE sobra.diferenca > 0
  AND ps.categoria = pf.categoria
ORDER BY sobra.diferenca DESC;


-- 6. Produtos parados
-- Produtos que têm saldo mas não tiveram nenhuma movimentação nos últimos 60 dias.
-- É mercadoria ocupando espaço e dinheiro parado, que pode precisar de promoção
-- ou de uma revisão na compra.
SELECT
    p.sku,
    p.nome,
    MAX(v.data_movimentacao) AS ultima_movimentacao,
    DATEDIFF(@data_referencia, MAX(v.data_movimentacao)) AS dias_sem_movimento,
    SUM(v.quantidade_com_sinal) AS saldo
FROM produto p
JOIN vw_movimentacao v ON v.id_produto = p.id_produto
WHERE v.data_movimentacao <= @data_referencia
GROUP BY p.id_produto, p.sku, p.nome
HAVING dias_sem_movimento > 60
   AND saldo > 0
ORDER BY dias_sem_movimento DESC;
