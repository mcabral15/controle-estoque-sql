-- 03_consultas.sql
-- Consultas do controle de estoque da Casa Aurora.
--
-- Os dados são de setembro a novembro de 2026, então uso uma data de referência fixa
-- em vez de CURDATE(). Se usasse a data de hoje, os resultados mudariam a cada dia.

USE casa_aurora;

SET @data_referencia = '2026-11-30';


-- 1. Saldo por produto
-- Soma as movimentações de cada produto multiplicando a quantidade pelo sinal do tipo.
-- Uso LEFT JOIN para que um produto sem nenhuma movimentação apareça com saldo zero
-- em vez de sumir da lista.
SELECT
    p.sku,
    p.nome,
    p.categoria,
    COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo
FROM produto p
LEFT JOIN movimentacao m
       ON m.id_produto = p.id_produto
      AND m.data_movimentacao <= @data_referencia
LEFT JOIN tipo_movimentacao t
       ON t.id_tipo = m.id_tipo
GROUP BY p.id_produto, p.sku, p.nome, p.categoria
ORDER BY p.sku;


-- 2. Produtos abaixo do estoque mínimo (lista de reposição)
-- Mesmo cálculo de saldo da consulta 1, mas filtrando com HAVING quem está abaixo do mínimo.
-- A coluna repor_ate_minimo mostra quanto falta para voltar ao mínimo.
SELECT
    p.sku,
    p.nome,
    p.estoque_minimo,
    COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo,
    p.estoque_minimo - COALESCE(SUM(m.quantidade * t.sinal), 0) AS repor_ate_minimo
FROM produto p
LEFT JOIN movimentacao m
       ON m.id_produto = p.id_produto
      AND m.data_movimentacao <= @data_referencia
LEFT JOIN tipo_movimentacao t
       ON t.id_tipo = m.id_tipo
GROUP BY p.id_produto, p.sku, p.nome, p.estoque_minimo
HAVING saldo < p.estoque_minimo
ORDER BY repor_ate_minimo DESC;


-- 3. Perdas por período e produto
-- Mostra quanto foi perdido de cada produto dentro de um intervalo de datas.
-- Para olhar outro período é só trocar as duas datas abaixo.
SET @perda_inicio = '2026-09-01';
SET @perda_fim    = '2026-11-30';

SELECT
    p.sku,
    p.nome,
    COUNT(*)          AS qtd_registros,
    SUM(m.quantidade) AS unidades_perdidas
FROM movimentacao m
JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
JOIN produto p           ON p.id_produto = m.id_produto
WHERE t.nome = 'Perda'
  AND m.data_movimentacao BETWEEN @perda_inicio AND @perda_fim
GROUP BY p.id_produto, p.sku, p.nome
ORDER BY unidades_perdidas DESC;

-- 3b. As mesmas perdas agrupadas por mês, para ver se aumentaram ou diminuíram.
SELECT
    DATE_FORMAT(m.data_movimentacao, '%Y-%m') AS mes,
    COUNT(*)          AS qtd_registros,
    SUM(m.quantidade) AS unidades_perdidas
FROM movimentacao m
JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
WHERE t.nome = 'Perda'
  AND m.data_movimentacao BETWEEN @perda_inicio AND @perda_fim
GROUP BY mes
ORDER BY mes;


-- 4. Divergência entre contagem física e sistema
-- Para cada contagem, calcula o saldo do sistema até a data da contagem e compara.
-- Diferença positiva = sobra (achou mais do que o sistema diz).
-- Diferença negativa = falta (achou menos).
-- Só aparecem os produtos em que a contagem não bateu.
WITH saldo_na_contagem AS (
    SELECT
        c.id_produto,
        c.data_contagem,
        c.quantidade_contada,
        COALESCE(SUM(m.quantidade * t.sinal), 0) AS saldo_sistema
    FROM contagem_fisica c
    LEFT JOIN movimentacao m
           ON m.id_produto = c.id_produto
          AND m.data_movimentacao <= c.data_contagem
    LEFT JOIN tipo_movimentacao t
           ON t.id_tipo = m.id_tipo
    GROUP BY c.id_contagem, c.id_produto, c.data_contagem, c.quantidade_contada
)
SELECT
    p.sku,
    p.nome,
    s.data_contagem,
    s.saldo_sistema,
    s.quantidade_contada,
    s.quantidade_contada - s.saldo_sistema AS diferenca
FROM saldo_na_contagem s
JOIN produto p ON p.id_produto = s.id_produto
WHERE s.quantidade_contada <> s.saldo_sistema
ORDER BY ABS(s.quantidade_contada - s.saldo_sistema) DESC;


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
        c.quantidade_contada - COALESCE(SUM(m.quantidade * t.sinal), 0) AS diferenca
    FROM contagem_fisica c
    LEFT JOIN movimentacao m
           ON m.id_produto = c.id_produto
          AND m.data_movimentacao <= c.data_contagem
    LEFT JOIN tipo_movimentacao t
           ON t.id_tipo = m.id_tipo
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
    MAX(m.data_movimentacao) AS ultima_movimentacao,
    DATEDIFF(@data_referencia, MAX(m.data_movimentacao)) AS dias_sem_movimento,
    SUM(m.quantidade * t.sinal) AS saldo
FROM produto p
JOIN movimentacao m      ON m.id_produto = p.id_produto
JOIN tipo_movimentacao t ON t.id_tipo = m.id_tipo
WHERE m.data_movimentacao <= @data_referencia
GROUP BY p.id_produto, p.sku, p.nome
HAVING dias_sem_movimento > 60
   AND saldo > 0
ORDER BY dias_sem_movimento DESC;
