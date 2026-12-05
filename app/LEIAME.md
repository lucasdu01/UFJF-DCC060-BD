# Protótipo: Gestão de estoque da mercearia

**DCC060 – Banco de Dados (UFJF, 2026.3) – Grupo 02**
Gustavo Jorge Estevam Peregrino, Letícia Melgar Floro, Lucas Goncalves Rocha

Aplicação web mínima, em Java com Spring Boot, que se comunica com o banco `mercearia`
(PostgreSQL). O acesso ao banco usa SQL explícito com `JdbcTemplate`, sem ORM, e todas
as consultas recebem os valores do usuário como parâmetros (`?`), nunca por concatenação
de texto no SQL.

## Telas

| URL | Tela | O que faz | Requisitos (seção 2) |
|---|---|---|---|
| `/` | Início | Menu com as duas telas | – |
| `/saidas/nova` | **Inserção**: registrar saída de lote | O usuário busca o produto pelo nome, escolhe o lote em uma lista (os vencidos aparecem marcados) e informa a quantidade, o motivo e o funcionário. Se o banco barrar a saída, a tela mostra a mensagem do gatilho ou da restrição. | RF04, RN01, RN08 |
| `/caderneta` | **Consulta com parâmetro**: saldo da caderneta | O usuário digita parte do nome do cliente e vê os débitos, os pagamentos, o saldo devedor e se o saldo passou do limite (visão `vw_saldo_caderneta`). | RF06, RF08, RN06 |

As regras de negócio **não** são verificadas no Java. O protótipo só envia o `INSERT`, e quem
aceita ou recusa a saída são os gatilhos e as restrições do banco (`06_triggers.sql` e `01_esquema.sql`).

## Pré-requisitos

- Java 17 ou superior (`java -version`)
- PostgreSQL 16, rodando em `localhost:5432`, com um usuário que possa criar bancos
- Não é preciso instalar o Maven: o projeto traz o Maven Wrapper (`mvnw`)

## 1. Criar e carregar o banco

Na pasta raiz da entrega (`grupo02/`, onde ficam `sql/` e `app/`):

```bash
dropdb   -U postgres --if-exists mercearia
createdb -U postgres mercearia
for f in sql/0*.sql; do psql -U postgres -d mercearia -f "$f"; done
```

Os scripts precisam rodar **com o `psql`**, nessa ordem: 01 esquema, 02 carga, 03 verificação,
04 consultas, 05 visões, 06 gatilhos, 07 índices. Eles usam comandos do cliente psql, como `\echo`,
e por isso não funcionam em outras ferramentas. Os erros que aparecem durante o 03, o 06 e o 07
são esperados: são os casos de teste que devem ser barrados.

A carga gera as datas a partir do dia em que é executada (`CURRENT_DATE`). Por isso, quais lotes
estão vencidos depende da data da carga.

## 2. Configurar a conexão

O arquivo `app/src/main/resources/application.properties` usa por padrão:

```properties
spring.datasource.url=jdbc:postgresql://localhost:5432/mercearia
spring.datasource.username=postgres
spring.datasource.password=postgres
```

Ajuste o usuário e a senha se forem diferentes na sua máquina.

## 3. Executar

```bash
cd app
./mvnw spring-boot:run          # no Windows: mvnw.cmd spring-boot:run
```

A primeira execução baixa as dependências e pode levar alguns minutos. Quando a aplicação
sobe, o console mostra:

```
Conectado ao banco: tabela saida com 233884 linhas
Started EstoqueMerceariaApplication in ...
```

Abra http://localhost:8080. Para parar, use `Ctrl+C`.

O console registra cada SQL executado e o valor de cada parâmetro, por exemplo:

```
Executing prepared SQL statement [SELECT ... FROM vw_saldo_caderneta WHERE cliente ILIKE ? ...]
Setting SQL statement parameter value: column index 1, parameter value [%ma%] ...
```

As saídas barradas pelo banco também aparecem no console, como `ERROR`, com o lote, a quantidade, o motivo e a mensagem do banco.

## 4. Roteiro de teste

Em **Registrar saída**, busque `leite` e teste:

| Lote escolhido | Quantidade | Motivo | Resultado esperado |
|---|---|---|---|
| um lote sem a marca VENCIDO | 1 | VENDA | Aceita. A mensagem mostra o saldo do lote antes e depois (gatilho de baixa `trg_saida_baixa_lote`). |
| um lote marcado **VENCIDO** | 1 | VENDA | Barrada pelo gatilho `trg_saida_valida`: `RN08: lote ... está vencido; a saída só é permitida com motivo DESCARTE`. |
| o mesmo lote vencido | 1 | DESCARTE | Aceita. |
| um lote sem a marca VENCIDO | maior que o saldo | VENDA | Barrada pela restrição `ck_lote_saldo` (RN01): o saldo do lote não pode ficar negativo, e a saída inteira é desfeita. |

Em **Caderneta**, busque `ma`. Os clientes com o saldo devedor acima do limite aparecem em vermelho.

Os testes gravam dados. Para voltar ao estado original, recrie o banco (passo 1).

## Estrutura do código

```
app/
├── pom.xml                         dependências (Spring Boot, JDBC, Thymeleaf, driver PostgreSQL)
└── src/main/
    ├── java/br/ufjf/dcc060/estoque_mercearia/
    │   ├── EstoqueMerceariaApplication.java    classe principal
    │   ├── controllers/            rotas HTTP: Home, Saida, Caderneta
    │   ├── db/
    │   │   ├── VerificaConexao.java          confere a conexão ao iniciar
    │   │   └── repositories/                 SQL parametrizado com JdbcTemplate
    │   └── models/                 classes que representam o resultado das consultas
    └── resources/
        ├── application.properties  conexão com o banco e logs do SQL
        └── templates/              telas em HTML com Thymeleaf
```

O fluxo de uma requisição é: navegador → **controller** → **repository** (SQL com `?`) → PostgreSQL.
O resultado volta como objetos de `models/` e é exibido pelo **template**.

## Melhorias futuras

O que está abaixo não faz parte do escopo da E6. São ideias para o projeto continuar depois da disciplina.

### Interface
- Aplicar um estilo visual (CSS próprio ou uma biblioteca leve, como Pico.css ou Bootstrap).
- Criar um layout comum com fragmentos do Thymeleaf (`th:fragment`), para o menu não ficar repetido em cada tela.
- Traduzir as mensagens do banco para um texto amigável ao usuário, mantendo o texto técnico só no log.
- Buscar o produto enquanto o usuário digita (autocomplete com `fetch` e um endpoint JSON).
- Paginar a lista de lotes e os resultados da caderneta.
- Depois de gravar, redirecionar para a mesma tela (padrão Post/Redirect/Get), para que o F5 não reenvie a saída.

### Novas telas
- Saída **FIADO**: criar o débito na caderneta e a saída na mesma transação (R13).
- Lançar pagamento na caderneta (o gatilho da RN05 já existe no banco).
- Registrar entrada de mercadoria e lotes (RF02, RN07, RN09).
- Lista de compras (visão `vw_lista_compras`) e envio de pedido ao fornecedor.
- Conferência de prateleira (RN02).
- Cadastros de produtos, clientes e fornecedores.

### Arquitetura
- Camada de serviço (`@Service`) com `@Transactional`, necessária quando uma operação tiver mais de um comando, como o fiado (débito + saída).
- Validar a entrada no servidor (Bean Validation, com `@NotBlank` e `@Positive`) antes de chegar ao banco.
- Tratar erros em um único lugar (`@ControllerAdvice`).

### Segurança
- Login com Spring Security, ligando os perfis DONA e ATENDENTE às roles `r_dona` e `r_atendente` que as visões já usam.
- Conectar com um usuário do banco de privilégios mínimos em vez do `postgres`.
- Tirar a senha do repositório e usar variáveis de ambiente.

### Infraestrutura e qualidade
- Versionar o esquema com migrações (Liquibase), para recriar o banco sem depender do psql. Para isso, os scripts precisam de uma versão sem os comandos do psql (`\echo`, `\set`) e sem os casos de teste.
- Subir o PostgreSQL com Docker Compose.
- Testes automatizados de integração com um banco real (Testcontainers).
