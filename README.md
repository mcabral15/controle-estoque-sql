# Controle de estoque em SQL

Banco de dados em MySQL para controlar o estoque da Casa Aurora, uma loja fictícia de chás e acessórios. Todos os produtos, quantidades e datas foram inventados.

<img src="prints/powerbi-visao-geral.png" alt="Visão geral do painel no Power BI" width="100%">

**Resultado principal:** são R$ 30.101,50 em estoque, 5 produtos abaixo do mínimo e perdas que mais que dobraram em três meses. Em 18 dos 30 produtos, o estoque mínimo cadastrado é mais que o dobro do que a venda pede.

## Objetivo

Trabalho com controle de estoque, e muitas das conferências do dia a dia são feitas na mão: ver o que está abaixo do mínimo, somar perdas, comparar a contagem física com o sistema. Montei este projeto para fazer essas mesmas análises com SQL e, depois, para calcular os indicadores que ajudam a decidir o que comprar e quanto manter em estoque.

O ponto principal do modelo é que o saldo não fica guardado em nenhuma tabela. Cada entrada, venda, perda, troca ou ajuste é registrado como uma movimentação, e o saldo é calculado somando essas movimentações. Assim dá para saber de onde veio cada número e o saldo nunca fica desatualizado.

## Tecnologias

- MySQL 8.4
- SQL (DDL, inserts e consultas com JOIN, GROUP BY, HAVING, CTE e funções de janela)
- Excel (painel com os resultados)
- Power BI (painel ligado direto ao MySQL, com medidas em DAX)
- Git e GitHub

## Modelo do banco

```mermaid
erDiagram
    PRODUTO ||--o{ MOVIMENTACAO : "tem"
    TIPO_MOVIMENTACAO ||--o{ MOVIMENTACAO : "classifica"
    PRODUTO ||--o{ CONTAGEM_FISICA : "é contado em"

    PRODUTO {
        int id_produto PK
        varchar sku UK
        varchar nome
        varchar categoria
        varchar unidade
        int estoque_minimo
        decimal custo_unitario
        date data_cadastro
    }
    TIPO_MOVIMENTACAO {
        int id_tipo PK
        varchar nome UK
        tinyint sinal "+1 soma, -1 subtrai"
        varchar descricao
    }
    MOVIMENTACAO {
        int id_movimentacao PK
        int id_produto FK
        int id_tipo FK
        int quantidade "sempre positiva"
        date data_movimentacao
        varchar observacao
    }
    CONTAGEM_FISICA {
        int id_contagem PK
        int id_produto FK
        date data_contagem
        int quantidade_contada
    }
```

A quantidade da movimentação é sempre positiva. Quem diz se ela soma ou subtrai é o campo `sinal` do tipo. Então o saldo de qualquer produto é `SUM(quantidade * sinal)`.

Como esse cálculo aparecia em quase toda consulta, criei duas views no `01_estrutura.sql`:

- `vw_movimentacao`: cada movimentação com o nome do tipo, a quantidade já com sinal e o valor em reais (quantidade x custo unitário).
- `vw_saldo`: o saldo e o valor do estoque de cada produto.

As consultas do 03 e do 04 usam essas views. Conferi que, depois da troca, os resultados antigos continuaram exatamente iguais.

Os tipos cadastrados são: entrada, saída, troca (entrada e saída), transporte, perda, degustação, retorno de degustação e ajuste (positivo e negativo). A troca e o ajuste foram divididos em dois tipos porque podem tanto somar quanto subtrair.

## Como executar

1. Instale o MySQL 8 (Server e cliente).
2. Rode os scripts na ordem, pelo terminal ou pelo MySQL Workbench:

```
mysql -u root -p --default-character-set=utf8mb4 < sql/01_estrutura.sql
mysql -u root -p --default-character-set=utf8mb4 < sql/02_dados.sql
mysql -u root -p --default-character-set=utf8mb4 --table < sql/03_consultas.sql
mysql -u root -p --default-character-set=utf8mb4 --table < sql/04_indicadores.sql
```

O `01_estrutura.sql` apaga e recria o banco `casa_aurora`, então dá para rodar quantas vezes quiser.

Arquivos:

- `sql/01_estrutura.sql`: criação do banco, das tabelas e das views
- `sql/02_dados.sql`: 30 produtos com custo unitário, 10 tipos de movimentação, 196 movimentações de setembro a novembro de 2026 e uma contagem física em 30/11/2026
- `sql/03_consultas.sql`: as consultas, cada uma com um comentário explicando o que faz
- `sql/04_indicadores.sql`: valor do estoque, curva ABC, giro, cobertura, ponto de pedido e estoque de segurança
- `docs/resultados-consultas.txt` e `docs/resultados-indicadores.txt`: a saída completa dos scripts 03 e 04
- `docs/painel-estoque.xlsx`: painel em Excel com os resultados
- `powerbi/painel-estoque.pbip`: painel no Power BI, lendo direto do banco `casa_aurora`
- `docs/csv/`: as quatro tabelas exportadas em CSV, para abrir no Excel ou no Power BI
- `prints/`: os gráficos usados neste README

Para abrir o painel do Power BI:

1. Rode o `01_estrutura.sql` e o `02_dados.sql` no MySQL.
2. Instale o MySQL Connector/NET, que o Power BI usa para falar com o MySQL.
3. Abra `powerbi/painel-estoque.pbip` no Power BI Desktop. Se o servidor ou o nome do banco forem outros, mude os parâmetros `ServidorMySQL` e `BancoMySQL` em Transformar dados > Editar parâmetros.
4. Clique em Atualizar e entre com o usuário do MySQL na aba "Banco de dados".

## Exemplos de resultado

As consultas usam 30/11/2026 como data de referência, para o resultado não mudar conforme o dia em que forem executadas.

**Produtos abaixo do estoque mínimo**

| sku | nome | estoque_minimo | saldo | repor_ate_minimo |
|---|---|---|---|---|
| ACE-009 | Batedor de Bambu para Matcha | 20 | 12 | 8 |
| CHA-014 | Chá Verde Matcha 30g | 25 | 18 | 7 |
| ACE-003 | Infusor de Aço Inox | 10 | 4 | 6 |
| CHA-002 | Chá Preto Earl Grey 100g | 25 | 21 | 4 |
| CHA-006 | Chá de Camomila 50g | 30 | 26 | 4 |

**Perdas por mês**

<img src="prints/perdas-por-mes.png" alt="Perdas por mês: 10 em setembro, 18 em outubro e 22 em novembro" width="420">

As perdas mais que dobraram em três meses. É o tipo de número que leva a olhar armazenagem e validade.

Em reais, usando o custo unitário, as perdas foram de R$ 241,00 em setembro, R$ 462,00 em outubro e R$ 553,50 em novembro, R$ 1.256,50 no total. Olhar em reais muda a ordem dos produtos: o Chá de Frutas Vermelhas perdeu mais unidades (9), mas quem mais pesou foi o Matcha, com só 3 unidades e R$ 174,00, porque é o chá mais caro.

**Divergência entre contagem física e sistema**

<img src="prints/divergencias-inventario.png" alt="Divergências do inventário por produto" width="620">

| sku | nome | saldo_sistema | quantidade_contada | diferenca |
|---|---|---|---|---|
| CHA-009 | Chá Rooibos Baunilha 100g | 68 | 74 | 6 |
| CHA-010 | Chá Rooibos Laranja 100g | 38 | 32 | -6 |
| CHA-007 | Chá de Hortelã 50g | 49 | 46 | -3 |
| ACE-005 | Xícara de Porcelana 200ml | 11 | 9 | -2 |
| ACE-004 | Infusor de Silicone | 22 | 23 | 1 |

Em reais, as faltas somam R$ 287,00 e as sobras R$ 225,50, um resultado líquido de R$ 61,50 negativo. Mostro faltas e sobras separadas porque elas não se anulam: a falta é mercadoria que sumiu, e a sobra quase sempre é erro de lançamento.

**Possível inversão de produtos**

| sku_sobra | produto_com_sobra | sobra | sku_falta | produto_com_falta | falta |
|---|---|---|---|---|---|
| CHA-009 | Chá Rooibos Baunilha 100g | 6 | CHA-010 | Chá Rooibos Laranja 100g | -6 |

Dois chás da mesma linha, com embalagem parecida, um sobrando e outro faltando a mesma quantidade. O mais provável é que um tenha sido vendido ou separado no lugar do outro. A consulta não prova isso, mas mostra por onde começar a conferência.

**Produtos parados há mais de 60 dias**

| sku | nome | ultima_movimentacao | dias_sem_movimento | saldo |
|---|---|---|---|---|
| ACE-002 | Bule de Ferro 800ml | 2026-09-12 | 79 | 15 |
| CHA-013 | Chá Oolong 50g | 2026-09-14 | 77 | 50 |
| ACE-012 | Jogo de Pires 4 unidades | 2026-09-14 | 77 | 24 |
| ACE-011 | Ampulheta 3 minutos | 2026-09-16 | 75 | 18 |

O resultado das outras consultas (saldo de todos os produtos e perdas por produto) está em `docs/resultados-consultas.txt`.

## Indicadores de estoque

O script `04_indicadores.sql` usa o custo unitário para olhar o estoque como dinheiro e como tempo. O período é de setembro a novembro de 2026 (91 dias), e a demanda considerada é só a venda. Perda, transporte e degustação tiram do estoque, mas não são procura do cliente.

**Curva ABC**

<img src="prints/curva-abc.png" alt="Curva ABC por valor vendido" width="100%">

Os produtos são ordenados pelo valor vendido (quantidade x custo), e o percentual acumulado é calculado com `SUM() OVER (ORDER BY ...)`. A classe A são os produtos que somam até 80% do valor, a B vai até 95% e a C é o resto.

| classe | produtos | % dos produtos | valor vendido | % do valor |
|---|---|---|---|---|
| A | 14 | 46,7 | R$ 8.845,50 | 82,0 |
| B | 8 | 26,7 | R$ 1.428,00 | 13,2 |
| C | 8 | 26,7 | R$ 517,50 | 4,8 |

A curva ficou mais "achatada" do que o normal (14 produtos para chegar a 80%), porque nos dados as vendas estão bem distribuídas entre os chás.

**Giro, cobertura e ponto de pedido**

<img src="prints/cobertura-estoque.png" alt="Os 15 produtos com menor cobertura em dias" width="620">

- Giro = quantidade vendida / estoque médio (média dos saldos no fim de cada mês).
- Cobertura = saldo atual / venda média por dia. Quantos dias o estoque dura.
- Ponto de pedido = venda por dia x (prazo do fornecedor + 30 dias até a próxima compra + 7 dias de segurança). Os prazos são fictícios: 7 dias para chá e 15 para acessório.

O resultado mais útil veio da comparação do ponto de pedido com o estoque mínimo do cadastro:

| situação | produtos |
|---|---|
| Comprar neste mês | 1 (Infusor de Aço Inox, com 28 dias de cobertura) |
| Mínimo do cadastro muito acima do necessário | 18 |
| OK | 11 |

Em 18 produtos o mínimo cadastrado é mais que o dobro do que a venda pede. Isso bate com o giro baixo desses mesmos produtos: estoque alto demais, que prende dinheiro.

**Estoque de segurança pelo desvio da venda**

No ponto de pedido acima a segurança é fixa, 7 dias para todo produto. Só que um produto que vende sempre parecido precisa de menos segurança do que um que vende 0 num dia e 5 no outro. Por isso calculei também a venda de cada produto em cada um dos 91 dias (com zero nos dias sem venda, usando uma CTE recursiva para gerar os dias) e o desvio padrão dela:

- estoque de segurança = 1,65 x desvio diário x raiz(prazo do fornecedor + 30 dias até a próxima compra)
- novo ponto de pedido = venda média por dia x (prazo + 30) + estoque de segurança

O 1,65 corresponde a cerca de 95% de chance de não faltar no ciclo de compra.

| sku | produto | saldo | ponto de pedido com 7 dias fixos | estoque de segurança | ponto de pedido com desvio | decisão |
|---|---|---|---|---|---|---|
| CHA-014 | Chá Verde Matcha 30g | 18 | 10 | 14 | 22 | passa a comprar |
| CHA-002 | Chá Preto Earl Grey 100g | 21 | 12 | 15 | 24 | passa a comprar |
| ACE-003 | Infusor de Aço Inox | 4 | 8 | 8 | 14 | comprar nos dois |

Com o desvio, dois chás que vendem de forma irregular entram na compra deste mês. São os mesmos dois que já estavam abaixo do mínimo na primeira consulta, então os dois cálculos apontam na mesma direção.

**Painel em Excel**

O arquivo `docs/painel-estoque.xlsx` junta os resultados em um painel: indicadores no topo, gráficos de valor por categoria, perdas e curva ABC, e uma aba para cada indicador, com filtro e formatação por cor.

<img src="prints/painel-excel.png" alt="Aba de resumo do painel em Excel" width="100%">

**Painel no Power BI**

Depois do Excel refiz o painel no Power BI, ligado direto ao banco. Ele lê a `vw_movimentacao` e as tabelas `produto` e `contagem_fisica`. O saldo é uma medida DAX que soma as movimentações até o último dia do período filtrado, então dá para ver o estoque no fim de qualquer mês. Os números batem com as consultas: R$ 30.101,50 de estoque, 5 produtos abaixo do mínimo, R$ 1.256,50 de perdas e R$ 287,00 de faltas no inventário.

A primeira página está na imagem do começo. Esta é a página de produtos:

<img src="prints/powerbi-produtos.png" alt="Página de produtos do painel no Power BI" width="100%">

## O que aprendi

- Modelar o estoque por movimentações, registrando cada evento em vez de só atualizar um número.
- Calcular o saldo a partir das movimentações, usando o sinal do tipo, em vez de guardar o saldo em uma coluna.
- Escrever consultas com JOIN e GROUP BY para juntar produto, tipo e movimentação e resumir os dados por produto e por período.
- Comparar a contagem física com o saldo do sistema na mesma data e usar essa diferença para apontar faltas, sobras e possíveis inversões.
- Usar funções de janela (`SUM() OVER`) para calcular percentual acumulado e participação no total sem precisar de subconsultas.
- Que um indicador sozinho diz pouco: o ponto de pedido só ficou útil quando comparei com o mínimo do cadastro e com o giro.
- Criar views para não repetir o mesmo cálculo e conferir que a troca não mudou nenhum resultado.
- Usar CTE recursiva para gerar os dias do período e o desvio padrão para dimensionar o estoque de segurança.
- Ligar o Power BI direto no MySQL e escrever em DAX um saldo acumulado até a data filtrada.
