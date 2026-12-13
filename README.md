# Controle de estoque em SQL

Banco de dados em MySQL para controlar o estoque da Casa Aurora, uma loja fictícia de chás e acessórios. Todos os produtos, quantidades e datas foram inventados.

## Objetivo

Trabalho com controle de estoque, e muitas das conferências do dia a dia são feitas na mão: ver o que está abaixo do mínimo, somar perdas, comparar a contagem física com o sistema. Montei este projeto para fazer essas mesmas análises com SQL.

O ponto principal do modelo é que o saldo não fica guardado em nenhuma tabela. Cada entrada, venda, perda, troca ou ajuste é registrado como uma movimentação, e o saldo é calculado somando essas movimentações. Assim dá para saber de onde veio cada número e o saldo nunca fica desatualizado.

## Tecnologias

- MySQL 8.4
- SQL (DDL, inserts e consultas com JOIN, GROUP BY, HAVING e CTE)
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

Os tipos cadastrados são: entrada, saída, troca (entrada e saída), transporte, perda, degustação, retorno de degustação e ajuste (positivo e negativo). A troca e o ajuste foram divididos em dois tipos porque podem tanto somar quanto subtrair.

## Como executar

1. Instale o MySQL 8 (Server e cliente).
2. Rode os scripts na ordem, pelo terminal ou pelo MySQL Workbench:

```
mysql -u root -p --default-character-set=utf8mb4 < sql/01_estrutura.sql
mysql -u root -p --default-character-set=utf8mb4 < sql/02_dados.sql
mysql -u root -p --default-character-set=utf8mb4 --table < sql/03_consultas.sql
```

O `01_estrutura.sql` apaga e recria o banco `casa_aurora`, então dá para rodar quantas vezes quiser.

Arquivos:

- `sql/01_estrutura.sql`: criação do banco e das tabelas
- `sql/02_dados.sql`: 30 produtos, 10 tipos de movimentação, 196 movimentações de setembro a novembro de 2026 e uma contagem física em 30/11/2026
- `sql/03_consultas.sql`: as consultas, cada uma com um comentário explicando o que faz
- `docs/resultados-consultas.txt`: a saída completa das consultas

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

| mes | qtd_registros | unidades_perdidas |
|---|---|---|
| 2026-09 | 4 | 10 |
| 2026-10 | 6 | 18 |
| 2026-11 | 8 | 22 |

**Divergência entre contagem física e sistema**

| sku | nome | saldo_sistema | quantidade_contada | diferenca |
|---|---|---|---|---|
| CHA-009 | Chá Rooibos Baunilha 100g | 68 | 74 | 6 |
| CHA-010 | Chá Rooibos Laranja 100g | 38 | 32 | -6 |
| CHA-007 | Chá de Hortelã 50g | 49 | 46 | -3 |
| ACE-005 | Xícara de Porcelana 200ml | 11 | 9 | -2 |
| ACE-004 | Infusor de Silicone | 22 | 23 | 1 |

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

## O que aprendi

- Modelar o estoque por movimentações, registrando cada evento em vez de só atualizar um número.
- Calcular o saldo a partir das movimentações, usando o sinal do tipo, em vez de guardar o saldo em uma coluna.
- Escrever consultas com JOIN e GROUP BY para juntar produto, tipo e movimentação e resumir os dados por produto e por período.
- Comparar a contagem física com o saldo do sistema na mesma data e usar essa diferença para apontar faltas, sobras e possíveis inversões.

## Próximos passos

- Guardar o custo unitário dos produtos para mostrar as perdas e as divergências em reais, não só em unidades.
- Criar views para o saldo e para a divergência, assim as outras consultas não precisam repetir o cálculo.
- Conectar o banco ao Power BI e montar um painel com reposição, perdas e divergências.
