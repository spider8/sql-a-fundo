import Foundation
import Testing
@testable import SQLCore

/// Respostas erradas mas plausíveis, uma ou mais por exercício do playground: o erro que o
/// exercício existe para ensinar e o deslize mais comum ao lado dele. Cada uma precisa ser
/// recusada por pelo menos um teste; se alguma passar, os testes do exercício estão frouxos.
enum WrongAnswers {
    static let playground: [String: [String]] = [
        "estoque-baixo": [
            "SELECT nome, estoque, preco FROM produtos WHERE ativo AND estoque <= 20 ORDER BY estoque, nome;",
            "SELECT nome, estoque, preco FROM produtos WHERE estoque < 20 ORDER BY estoque, nome;",
            "SELECT nome, estoque, preco FROM produtos WHERE ativo AND estoque < 20 ORDER BY estoque, nome DESC;",
        ],
        "cupom-null": [
            "SELECT id, cupom FROM pedidos WHERE status = 'pendente' AND cupom <> 'BEMVINDO10' ORDER BY id;",
            "SELECT id, cupom FROM pedidos WHERE status = 'pendente' AND cupom IS NULL ORDER BY id;",
        ],
        "itens-dezembro": [
            """
            SELECT p.id AS pedido_id, c.nome AS cliente, pr.nome AS produto, i.quantidade
            FROM pedidos p JOIN clientes c ON c.id = p.cliente_id
            JOIN itens_pedido i ON i.pedido_id = p.id JOIN produtos pr ON pr.id = i.produto_id
            WHERE p.criado_em BETWEEN '2025-12-01' AND '2025-12-31'
            ORDER BY pedido_id, produto;
            """,
            """
            SELECT p.id AS pedido_id, c.nome AS cliente, pr.nome AS produto, i.quantidade
            FROM pedidos p JOIN clientes c ON c.id = p.cliente_id
            JOIN itens_pedido i ON i.pedido_id = p.id JOIN produtos pr ON pr.id = i.produto_id
            WHERE p.criado_em >= '2025-12-01' AND p.criado_em <= '2026-01-01'
            ORDER BY pedido_id, produto;
            """,
            """
            SELECT p.id AS pedido_id, c.nome AS cliente, pr.nome AS produto, i.quantidade
            FROM pedidos p JOIN clientes c ON c.id = p.cliente_id
            JOIN itens_pedido i ON i.pedido_id = p.id JOIN produtos pr ON pr.id = i.produto_id
            WHERE extract(month FROM p.criado_em AT TIME ZONE 'UTC') = 12
              AND extract(year FROM p.criado_em AT TIME ZONE 'UTC') = 2025
            ORDER BY pedido_id, produto;
            """,
        ],
        "faturamento-categoria": [
            """
            SELECT c.nome AS categoria, sum(i.quantidade * i.preco_unitario) AS faturamento
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            JOIN produtos pr ON pr.id = i.produto_id JOIN categorias c ON c.id = pr.categoria_id
            WHERE p.status = 'entregue'
            GROUP BY c.nome HAVING sum(i.quantidade * i.preco_unitario) >= 20000
            ORDER BY faturamento DESC;
            """,
            """
            SELECT c.nome AS categoria, sum(i.quantidade * i.preco_unitario) AS faturamento
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            JOIN produtos pr ON pr.id = i.produto_id JOIN categorias c ON c.id = pr.categoria_id
            WHERE p.status <> 'cancelado'
            GROUP BY c.nome HAVING sum(i.quantidade * i.preco_unitario) > 20000
            ORDER BY faturamento DESC;
            """,
            """
            SELECT c.nome AS categoria, sum(i.quantidade * pr.preco) AS faturamento
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            JOIN produtos pr ON pr.id = i.produto_id JOIN categorias c ON c.id = pr.categoria_id
            WHERE p.status = 'entregue'
            GROUP BY c.nome HAVING sum(i.quantidade * pr.preco) > 20000
            ORDER BY faturamento DESC;
            """,
        ],
        "painel-mensal": [
            """
            SELECT date_trunc('month', criado_em)::date AS mes, count(*) AS pedidos,
                   count(status = 'entregue') AS entregues, count(status = 'cancelado') AS cancelados,
                   round(100.0 * count(status = 'cancelado') / count(*), 1) AS taxa_cancelamento
            FROM pedidos WHERE criado_em >= '2025-01-01' AND criado_em < '2026-01-01'
            GROUP BY 1 ORDER BY 1;
            """,
            """
            SELECT date_trunc('month', criado_em)::date AS mes, count(*) AS pedidos,
                   count(*) FILTER (WHERE status = 'entregue') AS entregues,
                   count(*) FILTER (WHERE status = 'cancelado') AS cancelados,
                   round(100 * count(*) FILTER (WHERE status = 'cancelado') / count(*), 1) AS taxa_cancelamento
            FROM pedidos WHERE criado_em >= '2025-01-01' AND criado_em < '2026-01-01'
            GROUP BY 1 ORDER BY 1;
            """,
            """
            SELECT date_trunc('month', criado_em)::date AS mes, count(*) AS pedidos,
                   count(*) FILTER (WHERE status = 'entregue') AS entregues,
                   count(*) FILTER (WHERE status = 'cancelado') AS cancelados,
                   round(100.0 * count(*) FILTER (WHERE status = 'cancelado') / count(*), 1) AS taxa_cancelamento
            FROM pedidos
            GROUP BY 1 ORDER BY 1;
            """,
        ],
        "pedidos-por-cliente": [
            """
            SELECT c.id AS cliente_id, c.nome, count(*) AS pedidos
            FROM clientes c LEFT JOIN pedidos p ON p.cliente_id = c.id AND p.status <> 'cancelado'
            GROUP BY c.id, c.nome;
            """,
            """
            SELECT c.id AS cliente_id, c.nome, count(p.id) AS pedidos
            FROM clientes c LEFT JOIN pedidos p ON p.cliente_id = c.id
            WHERE p.status <> 'cancelado'
            GROUP BY c.id, c.nome;
            """,
        ],
        "contagem-dupla": [
            """
            SELECT p.id AS pedido_id, sum(i.quantidade) AS itens, coalesce(sum(pg.valor), 0) AS pago
            FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
            LEFT JOIN pagamentos pg ON pg.pedido_id = p.id
            WHERE p.status = 'entregue' GROUP BY p.id;
            """,
            """
            SELECT p.id AS pedido_id, i.itens, pg.pago
            FROM pedidos p
            JOIN (SELECT pedido_id, sum(quantidade) AS itens FROM itens_pedido GROUP BY pedido_id) i ON i.pedido_id = p.id
            JOIN (SELECT pedido_id, sum(valor) AS pago FROM pagamentos GROUP BY pedido_id) pg ON pg.pedido_id = p.id
            WHERE p.status = 'entregue';
            """,
        ],
        "nunca-indicaram": [
            """
            SELECT c.id, c.nome FROM clientes c
            WHERE EXISTS (SELECT 1 FROM pedidos p WHERE p.cliente_id = c.id AND p.status <> 'cancelado')
              AND c.id NOT IN (SELECT indicado_por FROM clientes)
            ORDER BY c.id;
            """,
            """
            SELECT c.id, c.nome FROM clientes c
            WHERE EXISTS (SELECT 1 FROM pedidos p WHERE p.cliente_id = c.id)
              AND NOT EXISTS (SELECT 1 FROM clientes x WHERE x.indicado_por = c.id)
            ORDER BY c.id;
            """,
            """
            SELECT c.id, c.nome FROM clientes c
            WHERE NOT EXISTS (SELECT 1 FROM clientes x WHERE x.indicado_por = c.id)
            ORDER BY c.id;
            """,
        ],
        "ultima-avaliacao": [
            """
            SELECT produto_id, max(nota) AS nota, max(criado_em) AS criado_em, max(cliente_id) AS cliente_id
            FROM avaliacoes GROUP BY produto_id ORDER BY produto_id;
            """,
            """
            SELECT DISTINCT ON (produto_id) produto_id, nota, criado_em, cliente_id
            FROM avaliacoes ORDER BY produto_id, criado_em DESC, id;
            """,
        ],
        "acima-da-media": [
            """
            SELECT p.nome, p.categoria_id, p.preco,
                   round((SELECT avg(x.preco) FROM produtos x WHERE x.categoria_id = p.categoria_id), 2) AS media_categoria
            FROM produtos p
            WHERE p.preco >= (SELECT avg(x.preco) FROM produtos x WHERE x.categoria_id = p.categoria_id);
            """,
            """
            SELECT p.nome, p.categoria_id, p.preco, round((SELECT avg(preco) FROM produtos), 2) AS media_categoria
            FROM produtos p WHERE p.preco > (SELECT avg(preco) FROM produtos);
            """,
            """
            SELECT p.nome, p.categoria_id, p.preco,
                   round((SELECT avg(x.preco) FROM produtos x WHERE x.categoria_id = p.categoria_id AND x.ativo), 2) AS media_categoria
            FROM produtos p
            WHERE p.preco > (SELECT avg(x.preco) FROM produtos x WHERE x.categoria_id = p.categoria_id AND x.ativo);
            """,
        ],
        "acima-do-ticket": [
            """
            WITH gasto AS (
              SELECT p.cliente_id, sum(i.quantidade * i.preco_unitario) AS gasto
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              WHERE p.status = 'entregue' GROUP BY p.cliente_id)
            SELECT g.cliente_id, c.nome, g.gasto FROM gasto g JOIN clientes c ON c.id = g.cliente_id
            WHERE g.gasto > (SELECT sum(gasto) / (SELECT count(*) FROM clientes) FROM gasto)
            ORDER BY g.gasto DESC;
            """,
            """
            WITH gasto AS (
              SELECT p.cliente_id, sum(i.quantidade * i.preco_unitario) AS gasto
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              GROUP BY p.cliente_id)
            SELECT g.cliente_id, c.nome, g.gasto FROM gasto g JOIN clientes c ON c.id = g.cliente_id
            WHERE g.gasto > (SELECT avg(gasto) FROM gasto)
            ORDER BY g.gasto DESC;
            """,
        ],
        "top-vendidos": [
            """
            WITH vendas AS (
              SELECT pr.categoria_id, pr.nome AS produto, sum(i.quantidade) AS vendidos,
                     dense_rank() OVER (PARTITION BY pr.categoria_id ORDER BY sum(i.quantidade) DESC) AS posicao
              FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id JOIN produtos pr ON pr.id = i.produto_id
              WHERE p.status <> 'cancelado' GROUP BY pr.categoria_id, pr.nome)
            SELECT categoria_id, produto, vendidos, posicao FROM vendas WHERE posicao <= 2
            ORDER BY categoria_id, posicao, produto;
            """,
            """
            WITH vendas AS (
              SELECT pr.categoria_id, pr.nome AS produto, sum(i.quantidade) AS vendidos,
                     row_number() OVER (PARTITION BY pr.categoria_id ORDER BY sum(i.quantidade) DESC) AS posicao
              FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id JOIN produtos pr ON pr.id = i.produto_id
              WHERE p.status <> 'cancelado' GROUP BY pr.categoria_id, pr.nome)
            SELECT categoria_id, produto, vendidos, posicao FROM vendas WHERE posicao <= 2
            ORDER BY categoria_id, posicao, produto;
            """,
            """
            WITH vendas AS (
              SELECT pr.categoria_id, pr.nome AS produto, sum(i.quantidade) AS vendidos,
                     rank() OVER (PARTITION BY pr.categoria_id ORDER BY sum(i.quantidade) DESC) AS posicao
              FROM itens_pedido i JOIN produtos pr ON pr.id = i.produto_id
              GROUP BY pr.categoria_id, pr.nome)
            SELECT categoria_id, produto, vendidos, posicao FROM vendas WHERE posicao <= 2
            ORDER BY categoria_id, posicao, produto;
            """,
        ],
        "receita-mensal": [
            """
            WITH receita AS (
              SELECT date_trunc('month', p.criado_em)::date AS mes, sum(i.quantidade * i.preco_unitario) AS receita
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              WHERE p.status <> 'cancelado' AND p.criado_em >= '2025-01-01' AND p.criado_em < '2026-01-01'
              GROUP BY 1)
            SELECT mes, receita, sum(receita) OVER (ORDER BY mes) AS acumulada,
                   receita - lag(receita) OVER (ORDER BY mes) AS variacao
            FROM receita ORDER BY mes;
            """,
            """
            WITH meses AS (
              SELECT m::date AS mes FROM generate_series(date '2025-01-01', date '2025-12-01', interval '1 month') AS m
            ), receita AS (
              SELECT date_trunc('month', p.criado_em)::date AS mes, sum(i.quantidade * i.preco_unitario) AS receita
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              WHERE p.status <> 'cancelado' GROUP BY 1)
            SELECT m.mes, r.receita, sum(r.receita) OVER (ORDER BY m.mes) AS acumulada,
                   r.receita - lag(r.receita) OVER (ORDER BY m.mes) AS variacao
            FROM meses m LEFT JOIN receita r USING (mes) ORDER BY m.mes;
            """,
        ],
        "janela-7-dias": [
            """
            WITH diario AS (
              SELECT p.criado_em::date AS dia, sum(i.quantidade * i.preco_unitario) AS receita
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              WHERE p.status <> 'cancelado' GROUP BY 1)
            SELECT dia, receita, sum(receita) OVER (ORDER BY dia ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS receita_7d
            FROM diario ORDER BY dia;
            """,
            """
            WITH diario AS (
              SELECT p.criado_em::date AS dia, sum(i.quantidade * i.preco_unitario) AS receita
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              WHERE p.status <> 'cancelado' GROUP BY 1)
            SELECT dia, receita,
                   sum(receita) OVER (ORDER BY dia RANGE BETWEEN interval '7 days' PRECEDING AND CURRENT ROW) AS receita_7d
            FROM diario ORDER BY dia;
            """,
        ],
        "subtotais": [
            """
            SELECT coalesce(c.uf, 'TOTAL') AS uf, coalesce(p.status, 'TOTAL') AS status, count(*) AS pedidos
            FROM pedidos p JOIN clientes c ON c.id = p.cliente_id
            WHERE p.status <> 'cancelado' GROUP BY ROLLUP (c.uf, p.status);
            """,
            """
            SELECT CASE WHEN GROUPING(c.uf) = 1 THEN 'TOTAL' ELSE c.uf END AS uf,
                   CASE WHEN GROUPING(p.status) = 1 THEN 'TOTAL' ELSE p.status END AS status, count(*) AS pedidos
            FROM pedidos p JOIN clientes c ON c.id = p.cliente_id
            WHERE p.status <> 'cancelado' GROUP BY CUBE (c.uf, p.status);
            """,
        ],
        "organograma": [
            """
            WITH RECURSIVE organograma AS (
              SELECT id, nome, 0 AS nivel, nome AS caminho FROM funcionarios WHERE gerente_id IS NULL
              UNION ALL
              SELECT f.id, f.nome, o.nivel + 1, o.caminho || ' > ' || f.nome
              FROM funcionarios f JOIN organograma o ON f.gerente_id = o.id)
            SELECT id, nome, nivel, caminho FROM organograma ORDER BY caminho;
            """,
            """
            SELECT f.id, f.nome, CASE WHEN g.id IS NULL THEN 1 ELSE 2 END AS nivel,
                   coalesce(g.nome || ' > ', '') || f.nome AS caminho
            FROM funcionarios f LEFT JOIN funcionarios g ON g.id = f.gerente_id ORDER BY caminho;
            """,
        ],
        "cadeia-indicacoes": [
            """
            WITH RECURSIVE acima AS (
              SELECT c.id AS cliente_id, c.nome, c.indicado_por, 1 AS distancia
              FROM clientes c WHERE c.id = (SELECT indicado_por FROM clientes WHERE id = 24)
              UNION
              SELECT c.id, c.nome, c.indicado_por, a.distancia + 1
              FROM clientes c JOIN acima a ON c.id = a.indicado_por)
            SELECT cliente_id, nome, distancia FROM acima ORDER BY distancia;
            """,
            """
            WITH RECURSIVE acima AS (
              SELECT c.id AS cliente_id, c.nome, c.indicado_por, 0 AS distancia FROM clientes c WHERE c.id = 24
              UNION ALL
              SELECT c.id, c.nome, c.indicado_por, a.distancia + 1
              FROM clientes c JOIN acima a ON c.id = a.indicado_por
            ) CYCLE cliente_id SET em_ciclo USING caminho
            SELECT cliente_id, nome, distancia FROM acima WHERE NOT em_ciclo ORDER BY distancia;
            """,
        ],
        "ultimos-pedidos": [
            """
            SELECT cliente_id, pedido_id, criado_em, total FROM (
              SELECT p.cliente_id, p.id AS pedido_id, p.criado_em, sum(i.quantidade * i.preco_unitario) AS total,
                     row_number() OVER (PARTITION BY p.cliente_id ORDER BY p.criado_em DESC) AS n
              FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
              GROUP BY p.cliente_id, p.id, p.criado_em) x
            WHERE n <= 2 ORDER BY cliente_id, criado_em DESC;
            """,
            """
            SELECT cliente_id, pedido_id, criado_em, total FROM (
              SELECT p.cliente_id, p.id AS pedido_id, p.criado_em,
                     (SELECT sum(quantidade * preco_unitario) FROM itens_pedido WHERE pedido_id = p.id) AS total,
                     row_number() OVER (PARTITION BY p.cliente_id ORDER BY p.criado_em DESC) AS n
              FROM pedidos p) x
            WHERE n <= 2 ORDER BY cliente_id, criado_em DESC;
            """,
        ],
        "livros-longos": [
            """
            SELECT nome, atributos ->> 'autor' AS autor, (atributos ->> 'paginas')::int AS paginas
            FROM produtos WHERE atributos ->> 'paginas' > '350' AND NOT tags @> ARRAY['classico']
            ORDER BY paginas DESC;
            """,
            """
            SELECT nome, atributos ->> 'autor' AS autor, (atributos ->> 'paginas')::int AS paginas
            FROM produtos WHERE (atributos ->> 'paginas')::int > 350
            ORDER BY paginas DESC;
            """,
        ],
        "meses-seguidos": [
            """
            WITH ilhas AS (
              SELECT cliente_id, date_trunc('month', criado_em)::date AS mes,
                     date_trunc('month', criado_em)::date
                       - (row_number() OVER (PARTITION BY cliente_id ORDER BY criado_em)) * interval '1 month' AS chave
              FROM pedidos WHERE status <> 'cancelado')
            SELECT cliente_id, min(mes) AS inicio, max(mes) AS fim, count(*) AS meses
            FROM ilhas GROUP BY cliente_id, chave HAVING count(*) >= 3
            ORDER BY meses DESC, cliente_id, inicio;
            """,
            """
            WITH m AS (
              SELECT DISTINCT cliente_id, date_trunc('month', criado_em)::date AS mes
              FROM pedidos WHERE status <> 'cancelado')
            SELECT cliente_id, min(mes) AS inicio, max(mes) AS fim, count(*) AS meses
            FROM m GROUP BY cliente_id HAVING count(*) >= 3
            ORDER BY meses DESC, cliente_id, inicio;
            """,
            """
            WITH m AS (
              SELECT DISTINCT cliente_id, date_trunc('month', criado_em)::date AS mes
              FROM pedidos WHERE status <> 'cancelado'
            ), ilhas AS (
              SELECT cliente_id, mes,
                     extract(month FROM mes) - row_number() OVER (PARTITION BY cliente_id ORDER BY mes) AS chave
              FROM m)
            SELECT cliente_id, min(mes) AS inicio, max(mes) AS fim, count(*) AS meses
            FROM ilhas GROUP BY cliente_id, chave HAVING count(*) >= 3
            ORDER BY meses DESC, cliente_id, inicio;
            """,
        ],
        "cobrar-pendentes": [
            """
            INSERT INTO pagamentos (id, pedido_id, metodo, valor, pago_em)
            SELECT (SELECT count(*) FROM pagamentos) + row_number() OVER (ORDER BY p.id),
                   p.id, 'pix', sum(i.quantidade * i.preco_unitario), NULL
            FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
            WHERE p.status = 'pendente' AND NOT EXISTS (SELECT 1 FROM pagamentos x WHERE x.pedido_id = p.id)
            GROUP BY p.id RETURNING id, pedido_id, valor;
            """,
            """
            INSERT INTO pagamentos (id, pedido_id, metodo, valor, pago_em)
            SELECT (SELECT max(id) FROM pagamentos) + row_number() OVER (ORDER BY p.id),
                   p.id, 'pix', sum(i.quantidade * i.preco_unitario), NULL
            FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
            WHERE p.status = 'pendente'
            GROUP BY p.id RETURNING id, pedido_id, valor;
            """,
            """
            INSERT INTO pagamentos (id, pedido_id, metodo, valor, pago_em)
            SELECT (SELECT max(id) FROM pagamentos) + row_number() OVER (ORDER BY p.id),
                   p.id, 'pix', sum(i.quantidade * i.preco_unitario), now()
            FROM pedidos p JOIN itens_pedido i ON i.pedido_id = p.id
            WHERE p.status = 'pendente' AND NOT EXISTS (SELECT 1 FROM pagamentos x WHERE x.pedido_id = p.id)
            GROUP BY p.id RETURNING id, pedido_id, valor;
            """,
        ],
        "baixar-estoque": [
            """
            UPDATE produtos pr SET estoque = pr.estoque - v.vendidos
            FROM (SELECT i.produto_id, sum(i.quantidade) AS vendidos
                  FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
                  WHERE p.status = 'pago' GROUP BY i.produto_id) v
            WHERE v.produto_id = pr.id;
            """,
            """
            UPDATE produtos pr SET estoque = greatest(pr.estoque - i.quantidade, 0)
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            WHERE p.status = 'pago' AND i.produto_id = pr.id;
            """,
        ],
        "arquivar-avaliacoes": [
            """
            INSERT INTO avaliacoes_arquivo (id, produto_id, nota)
            SELECT id, produto_id, nota FROM avaliacoes WHERE nota <= 2 AND criado_em < '2025-07-01';
            DELETE FROM avaliacoes WHERE nota <= 2 AND criado_em < '2025-07-01';
            """,
            """
            WITH apagadas AS (
              DELETE FROM avaliacoes WHERE nota <= 2 AND criado_em <= '2025-07-01' RETURNING id, produto_id, nota)
            INSERT INTO avaliacoes_arquivo (id, produto_id, nota) SELECT id, produto_id, nota FROM apagadas;
            """,
            """
            WITH apagadas AS (
              DELETE FROM avaliacoes WHERE nota < 2 AND criado_em < '2025-07-01' RETURNING id, produto_id, nota)
            INSERT INTO avaliacoes_arquivo (id, produto_id, nota) SELECT id, produto_id, nota FROM apagadas;
            """,
        ],
        "upsert-vendas": [
            """
            INSERT INTO vendas_produto (produto_id, unidades, atualizado_em)
            SELECT i.produto_id, sum(i.quantidade), date '2025-12-31'
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            WHERE p.criado_em >= '2025-12-01' AND p.criado_em < '2026-01-01' AND p.status <> 'cancelado'
            GROUP BY i.produto_id
            ON CONFLICT (produto_id) DO UPDATE
            SET unidades = EXCLUDED.unidades, atualizado_em = EXCLUDED.atualizado_em;
            """,
            """
            INSERT INTO vendas_produto (produto_id, unidades, atualizado_em)
            SELECT i.produto_id, sum(i.quantidade), date '2025-12-31'
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            WHERE p.criado_em >= '2025-12-01' AND p.criado_em < '2026-01-01'
            GROUP BY i.produto_id
            ON CONFLICT (produto_id) DO UPDATE
            SET unidades = vendas_produto.unidades + EXCLUDED.unidades, atualizado_em = EXCLUDED.atualizado_em;
            """,
            """
            INSERT INTO vendas_produto (produto_id, unidades, atualizado_em)
            SELECT i.produto_id, sum(i.quantidade), date '2025-12-31'
            FROM itens_pedido i JOIN pedidos p ON p.id = i.pedido_id
            WHERE p.criado_em >= '2025-12-01' AND p.criado_em < '2026-01-01' AND p.status <> 'cancelado'
            GROUP BY i.produto_id
            ON CONFLICT (produto_id) DO NOTHING;
            """,
        ],
        "sincronizar-catalogo": [
            """
            MERGE INTO produtos p USING feed_livros f ON f.produto_id = p.id
            WHEN MATCHED THEN UPDATE SET preco = f.preco, estoque = f.estoque
            WHEN NOT MATCHED THEN INSERT (id, nome, categoria_id, preco, estoque)
              VALUES (f.produto_id, f.nome, f.categoria_id, f.preco, f.estoque)
            WHEN NOT MATCHED BY SOURCE AND p.categoria_id IN (12, 13) AND p.ativo THEN UPDATE SET ativo = false
            RETURNING merge_action() AS acao, p.id;
            """,
            """
            MERGE INTO produtos p USING feed_livros f ON f.produto_id = p.id
            WHEN MATCHED AND (p.preco, p.estoque) IS DISTINCT FROM (f.preco, f.estoque) THEN
              UPDATE SET preco = f.preco, estoque = f.estoque
            WHEN NOT MATCHED THEN INSERT (id, nome, categoria_id, preco, estoque)
              VALUES (f.produto_id, f.nome, f.categoria_id, f.preco, f.estoque)
            WHEN NOT MATCHED BY SOURCE AND p.ativo THEN UPDATE SET ativo = false
            RETURNING merge_action() AS acao, p.id;
            """,
            """
            MERGE INTO produtos p USING feed_livros f ON f.produto_id = p.id
            WHEN MATCHED AND (p.preco, p.estoque) IS DISTINCT FROM (f.preco, f.estoque) THEN
              UPDATE SET preco = f.preco, estoque = f.estoque
            WHEN NOT MATCHED THEN INSERT (id, nome, categoria_id, preco, estoque)
              VALUES (f.produto_id, f.nome, f.categoria_id, f.preco, f.estoque)
            WHEN NOT MATCHED BY SOURCE AND p.categoria_id IN (12, 13) THEN UPDATE SET ativo = false
            RETURNING merge_action() AS acao, p.id;
            """,
        ],
        "tabela-cupons": [
            """
            CREATE TABLE cupons (
              codigo text NOT NULL UNIQUE, desconto_pct int NOT NULL CHECK (desconto_pct BETWEEN 1 AND 90),
              valido_de date NOT NULL, valido_ate date NOT NULL, uso_maximo int CHECK (uso_maximo > 0),
              categoria_id int REFERENCES categorias (id), CHECK (valido_ate > valido_de));
            """,
            """
            CREATE TABLE cupons (
              codigo text NOT NULL, desconto_pct int NOT NULL CHECK (desconto_pct BETWEEN 1 AND 90),
              valido_de date NOT NULL, valido_ate date NOT NULL, uso_maximo int CHECK (uso_maximo > 0),
              categoria_id int REFERENCES categorias (id), CHECK (valido_ate >= valido_de));
            CREATE UNIQUE INDEX cupons_codigo_key ON cupons (lower(codigo));
            """,
            """
            CREATE TABLE cupons (
              codigo text NOT NULL, desconto_pct int CHECK (desconto_pct > 0 AND desconto_pct < 90),
              valido_de date NOT NULL, valido_ate date NOT NULL, uso_maximo int CHECK (uso_maximo > 0),
              categoria_id int REFERENCES categorias (id), CHECK (valido_ate > valido_de));
            CREATE UNIQUE INDEX cupons_codigo_key ON cupons (lower(codigo));
            """,
        ],
        "reservas-sala": [
            """
            CREATE TABLE reservas (
              id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, sala int NOT NULL,
              funcionario_id int NOT NULL REFERENCES funcionarios (id), periodo tstzrange NOT NULL,
              CHECK (NOT isempty(periodo) AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)),
              EXCLUDE USING gist (periodo WITH &&));
            """,
            """
            CREATE TABLE reservas (
              id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, sala int NOT NULL,
              funcionario_id int NOT NULL REFERENCES funcionarios (id), periodo tstzrange NOT NULL,
              EXCLUDE USING gist (sala WITH =, periodo WITH &&));
            """,
            """
            CREATE TABLE reservas (
              id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, sala int NOT NULL,
              funcionario_id int NOT NULL REFERENCES funcionarios (id), periodo tstzrange NOT NULL,
              CHECK (NOT isempty(periodo) AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)),
              UNIQUE (sala, periodo));
            """,
        ],
        "tags-normalizadas": [
            """
            CREATE TABLE tags (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, nome text NOT NULL UNIQUE);
            CREATE TABLE produto_tags (
              produto_id int NOT NULL REFERENCES produtos (id), tag_id int NOT NULL REFERENCES tags (id));
            INSERT INTO tags (nome) SELECT DISTINCT unnest(tags) FROM produtos;
            INSERT INTO produto_tags (produto_id, tag_id)
            SELECT p.id, t.id FROM produtos p CROSS JOIN LATERAL unnest(p.tags) AS u(nome) JOIN tags t ON t.nome = u.nome;
            """,
            """
            CREATE TABLE tags (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, nome text NOT NULL);
            CREATE TABLE produto_tags (
              produto_id int NOT NULL REFERENCES produtos (id), tag_id int NOT NULL REFERENCES tags (id),
              PRIMARY KEY (produto_id, tag_id));
            INSERT INTO tags (nome) SELECT DISTINCT unnest(tags) FROM produtos;
            INSERT INTO produto_tags (produto_id, tag_id)
            SELECT DISTINCT p.id, t.id FROM produtos p CROSS JOIN LATERAL unnest(p.tags) AS u(nome) JOIN tags t ON t.nome = u.nome;
            """,
            """
            CREATE TABLE tags (id int PRIMARY KEY, nome text NOT NULL UNIQUE);
            CREATE TABLE produto_tags (
              produto_id int NOT NULL REFERENCES produtos (id), tag_id int NOT NULL REFERENCES tags (id),
              PRIMARY KEY (produto_id, tag_id));
            INSERT INTO tags (id, nome) SELECT row_number() OVER (), nome FROM (SELECT DISTINCT unnest(tags) AS nome FROM produtos) x;
            INSERT INTO produto_tags (produto_id, tag_id)
            SELECT DISTINCT p.id, t.id FROM produtos p CROSS JOIN LATERAL unnest(p.tags) AS u(nome) JOIN tags t ON t.nome = u.nome;
            """,
        ],
        "indice-cobertura": [
            "CREATE INDEX vendas_extrato_idx ON vendas (usuario_id, criado_em);",
            "CREATE INDEX vendas_extrato_idx ON vendas (criado_em, usuario_id) INCLUDE (total);",
            "CREATE INDEX vendas_extrato_idx ON vendas (usuario_id) INCLUDE (criado_em, total);",
        ],
        "sargable": [
            "SELECT id, total FROM vendas WHERE criado_em BETWEEN '2025-03-01' AND '2025-03-31' AND canal = 'parceiro';",
            "SELECT id, total FROM vendas WHERE criado_em >= '2025-03-01' AND criado_em <= '2025-04-01' AND canal = 'parceiro';",
            "SELECT id, total FROM vendas WHERE to_char(criado_em, 'YYYY-MM') = '2025-03' AND canal = 'parceiro';",
        ],
        "email-sem-caixa": [
            "CREATE INDEX usuarios_email_lower_idx ON usuarios (lower(email));",
            "CREATE UNIQUE INDEX usuarios_email_upper_key ON usuarios (upper(email));",
        ],
        "indice-parcial": [
            "CREATE INDEX vendas_pendentes_idx ON vendas (status, criado_em);",
            "CREATE INDEX vendas_pendentes_idx ON vendas (id) WHERE status = 'pendente';",
        ],
        "fk-sem-indice": [
            "CREATE INDEX devolucoes_motivo_venda_idx ON devolucoes (motivo, venda_id);",
            "CREATE INDEX vendas_usuario_criado_idx ON vendas (usuario_id, criado_em);",
        ],
        "keyset": [
            """
            CREATE INDEX vendas_criado_em_id_idx ON vendas (criado_em, id);
            DROP INDEX vendas_criado_em_idx;
            PREPARE proxima_pagina(timestamptz, int) AS
            SELECT id, criado_em, total FROM vendas WHERE criado_em > $1 ORDER BY criado_em, id LIMIT 20;
            """,
            """
            CREATE INDEX vendas_criado_em_id_idx ON vendas (criado_em, id);
            DROP INDEX vendas_criado_em_idx;
            PREPARE proxima_pagina(timestamptz, int) AS
            SELECT id, criado_em, total FROM vendas WHERE criado_em >= $1 AND id > $2 ORDER BY criado_em, id LIMIT 20;
            """,
            """
            PREPARE proxima_pagina(timestamptz, int) AS
            SELECT id, criado_em, total FROM vendas WHERE (criado_em, id) > ($1, $2) ORDER BY criado_em, id LIMIT 20;
            """,
        ],
    ]
}

extension DatabaseTests {
    @Test func plausibleWrongAnswersAreRejected() async throws {
        let book = try ExerciseBook.load(from: ResourceLocator.directory)
        #expect(Set(book.exercises.map(\.id)) == Set(WrongAnswers.playground.keys), "todo exercício tem respostas erradas, e só eles")
        var accepted: [String] = []
        for ex in book.exercises {
            for (n, wrong) in (WrongAnswers.playground[ex.id] ?? []).enumerated() {
                var all = true
                for i in ex.tests.indices where all {
                    // Um índice criado por uma resposta errada muda as estimativas: cópia nova.
                    let c = try Self.grader(fresh: ex.tests[i].check == .plan)
                    let r = try await c.perform { c in try PlaygroundGrader.run(c, exercise: ex, testIndex: i, code: wrong) }
                    all = r.passed
                }
                if all { accepted.append("\(ex.id) #\(n + 1)") }
            }
        }
        #expect(accepted.isEmpty, "respostas erradas que passaram em todos os testes: \(accepted)")
    }

    /// Nos exercícios do guia a correção compara com a solução num cenário só. O mínimo que ela
    /// precisa recusar: o editor como veio, uma resposta que não faz nada e, quando o resultado
    /// tem linhas, o mesmo resultado sem a primeira.
    @Test func guideChecksRejectDoingNothing() async throws {
        let guide = try Guide.load(from: ResourceLocator.directory)
        let items = guide.chapters.flatMap { ch in
            ch.exercises.filter { $0.check != .none }.map { (ex: $0, searchPath: Self.searchPath(forChapter: ch.id)) }
        }
        func attempts(_ ex: GuideExercise) -> [String] {
            var out = ["SELECT 1 AS nada;"]
            let starter = SQLText.stripComments(ex.starter).trimmingCharacters(in: .whitespacesAndNewlines)
            if !starter.isEmpty { out.append(ex.starter) }
            if ex.check == .result {
                let statements = SQLText.split(ex.solution).filter { !SQLText.isTxControl($0.text) }
                if statements.count == 1, let s = statements.first, SQLText.isQueryish(s.text),
                   s.text.range(of: #"^\s*(SELECT|WITH|TABLE|VALUES)\b"#, options: [.regularExpression, .caseInsensitive]) != nil,
                   s.text.range(of: #"\b(INSERT|UPDATE|DELETE|MERGE)\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
                    out.append("SELECT * FROM (\(ScriptRunner.trimSemicolon(s.text))) AS sem_a_primeira OFFSET 1;")
                }
            }
            return out
        }
        _ = try Self.grader(fresh: true)
        let shared = items.filter { $0.ex.check != .plan }
        var accepted = try await withThrowingTaskGroup(of: [String].self) { group in
            for lane in 0..<4 {
                group.addTask {
                    let c = try Self.grader(fresh: false)
                    var out: [String] = []
                    for item in shared.enumerated() where item.offset % 4 == lane {
                        for (n, code) in attempts(item.element.ex).enumerated() {
                            let v = try await c.perform { c in
                                try GuideGrader.check(c, item.element.ex, code: code, searchPath: item.element.searchPath)
                            }
                            if v.ok { out.append("\(item.element.ex.id) [\(item.element.ex.check.rawValue)] tentativa \(n + 1)") }
                        }
                    }
                    return out
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }
        }
        for item in items where item.ex.check == .plan {
            for (n, code) in attempts(item.ex).enumerated() {
                let c = try Self.grader(fresh: true)
                let v = try await c.perform { c in try GuideGrader.check(c, item.ex, code: code, searchPath: item.searchPath) }
                if v.ok { accepted.append("\(item.ex.id) [plan] tentativa \(n + 1)") }
            }
        }
        #expect(accepted.isEmpty, "\(accepted.count) correções aceitam uma resposta vazia:\n\(accepted.sorted().joined(separator: "\n"))")
    }
}

extension DatabaseTests {
    /// Os exemplos são os fatos que o texto afirma: cada um roda sem erro no PostgreSQL do app,
    /// salvo os que existem para mostrar um erro, e esses terminam no SQLSTATE anunciado.
    @Test func guideExamplesRunAsAnnounced() async throws {
        let guide = try Guide.load(from: ResourceLocator.directory)
        var surprises: [String] = []
        for ch in guide.chapters {
            // Exemplos que gravam mudam o banco para os seguintes do mesmo capítulo, como no app.
            let c = try Self.grader(fresh: true)
            let searchPath = Self.searchPath(forChapter: ch.id)
            for block in ch.sections.flatMap(\.blocks) {
                guard case .example(let ex) = block else { continue }
                let run = try await c.perform { c in
                    try ScriptRunner.run(c, ex.sql, searchPath: searchPath, mode: ex.mode, continueOnError: ex.continueOnError, timeoutMs: 20_000)
                }
                let code = run.error?.code
                if ex.continueOnError {
                    if let want = ex.expectError, !run.statements.contains(where: { $0.error?.code == want }) {
                        surprises.append("\(ex.id): esperava \(want) em algum comando")
                    }
                } else if code != ex.expectError {
                    surprises.append("\(ex.id): esperava \(ex.expectError ?? "sem erro"), veio \(code ?? "sem erro") \(run.error?.message ?? "")")
                }
            }
        }
        #expect(surprises.isEmpty, "\(surprises.count) exemplos:\n\(surprises.joined(separator: "\n"))")
    }

    /// Links internos do texto ("#c04", "#c04-5") apontam para capítulos e seções que existem.
    @Test func crossReferencesResolve() throws {
        let guide = try Guide.load(from: ResourceLocator.directory)
        let data = try Data(contentsOf: ResourceLocator.directory.appendingPathComponent("guide.json"))
        let text = String(decoding: data, as: UTF8.self)
        let sections = Set(guide.chapters.flatMap { $0.sections.map(\.id) })
        let chapters = Set(guide.chapters.map(\.id))
        var dead = Set<String>()
        for match in text.matches(of: /href=\\"#(c\d\d(?:-\d+)?)\\"/) {
            let target = String(match.1)
            if !chapters.contains(target), !sections.contains(target) { dead.insert(target) }
        }
        #expect(dead.isEmpty, "\(dead.sorted())")
    }
}
