# Protótipo: Gestão de estoque da mercearia

**DCC060 – Banco de Dados (UFJF, 2026.3) – Grupo 02**
Gustavo Jorge Estevam Peregrino, Letícia Melgar Floro, Lucas Goncalves Rocha

Repositório: https://github.com/lucasdu01/UFJF-DCC060-BD

Aplicação web mínima, em Java com Spring Boot, que se comunica com o banco `mercearia`
(PostgreSQL). O acesso ao banco usa SQL explícito com `JdbcTemplate`, sem ORM, e todas
as consultas recebem os valores do usuário como parâmetros (`?`), nunca por concatenação
de texto no SQL.

## Telas

| URL            | Tela                                           | O que faz                                                                                                                                                                                                                          | Requisitos (seção 2) |
|----------------|------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------|
| `/`            | Início                                         | Menu com as duas telas                                                                                                                                                                                                             | –                    |
| `/saidas/nova` | **Inserção**: registrar saída de lote          | O usuário busca o produto pelo nome, escolhe o lote em uma lista (os vencidos aparecem marcados) e informa a quantidade, o motivo e o funcionário. Se o banco barrar a saída, a tela mostra a mensagem do gatilho ou da restrição. | RF04, RN01, RN08     |
| `/caderneta`   | **Consulta com parâmetro**: saldo da caderneta | O usuário digita parte do nome do cliente e vê os débitos, os pagamentos, o saldo devedor e se o saldo passou do limite (visão `vw_saldo_caderneta`).                                                                              | RF06, RF08, RN06     |

As regras de negócio **não** são verificadas no Java. O protótipo só envia o `INSERT`, e quem
aceita ou recusa a saída são os gatilhos e as restrições do banco (`06_triggers.sql` e `01_esquema.sql`).

## Pré-requisitos

- Java 17 ou superior (`java -version`)
- PostgreSQL 16, rodando em `localhost:5432`, com um usuário que possa criar bancos
- Os programas `psql`, `createdb` e `dropdb` no PATH (`psql --version`)
- Não é preciso instalar o Maven: o projeto traz o Maven Wrapper (`mvnw` / `mvnw.cmd`)

| Sistema                      | Onde ficam `psql`, `createdb` e `dropdb`                                          |
|------------------------------|-----------------------------------------------------------------------------------|
| macOS (Homebrew)             | `/opt/homebrew/opt/postgresql@16/bin` (Intel: `/usr/local/opt/postgresql@16/bin`) |
| Windows (instalador oficial) | `C:\Program Files\PostgreSQL\16\bin`                                              |
| Linux (apt/dnf)              | `/usr/bin` (pacote `postgresql-client`)                                           |

## 1. Criar e carregar o banco

Os comandos são executados **dentro** da pasta da entrega, onde ficam `sql/` e `app/`. Entre nela antes:

```bash
cd grupo02_E6
```

Se o `psql` responder `no matches found: sql/0*.sql`, o terminal está na pasta errada. Nesse caso,
o banco criado pelo `createdb` fica vazio e a aplicação para com `relation "saida" does not exist`.

### macOS

```bash
dropdb   -U postgres --if-exists mercearia
createdb -U postgres mercearia
for f in sql/0*.sql; do psql -U postgres -d mercearia -P pager=off -f "$f"; done
```

O `-P pager=off` (usado em todos os sistemas) faz o psql mostrar os resultados longos direto na tela, sem abrir o
paginador; sem ele, é preciso apertar `q` a cada consulta ou teste que não cabe na janela.

### Linux

```bash
dropdb   -h localhost -U postgres --if-exists mercearia
createdb -h localhost -U postgres mercearia
for f in sql/0*.sql; do psql -h localhost -U postgres -d mercearia -P pager=off -f "$f"; done
```

O `-h localhost` conecta por TCP e pede a senha do usuário `postgres`. Sem ele, muitas
distribuições usam autenticação `peer`, que só aceita o usuário do sistema de mesmo nome
(nesse caso, rode os comandos com `sudo -u postgres`, sem o `-U postgres`).

### Windows (PowerShell)

```powershell
$env:PGCLIENTENCODING = "UTF8"
dropdb   -U postgres --if-exists mercearia
createdb -U postgres mercearia
Get-ChildItem sql\0*.sql | Sort-Object Name | ForEach-Object { psql -U postgres -d mercearia -P pager=off -f $_.FullName }
```

O `PGCLIENTENCODING` garante que os acentos dos scripts cheguem certos ao banco, já que o
console do Windows não usa UTF-8 por padrão. No Prompt de Comando (cmd), o equivalente é:

```bat
set PGCLIENTENCODING=UTF8
dropdb   -U postgres --if-exists mercearia
createdb -U postgres mercearia
for %f in (sql\0*.sql) do psql -U postgres -d mercearia -P pager=off -f "%f"
```

### Executar um script por vez

Use esta forma se o laço acima der erro no meio, ou se quiser rodar só um script específico
(por exemplo, ver de novo as consultas ou os testes dos gatilhos). Na pasta da entrega:

```bash
psql -U postgres -d mercearia -P pager=off -f sql/01_esquema.sql
psql -U postgres -d mercearia -P pager=off -f sql/02_carga.sql
psql -U postgres -d mercearia -P pager=off -f sql/03_verificacao.sql
psql -U postgres -d mercearia -P pager=off -f sql/04_consultas.sql
psql -U postgres -d mercearia -P pager=off -f sql/05_visoes.sql
psql -U postgres -d mercearia -P pager=off -f sql/06_triggers.sql
psql -U postgres -d mercearia -P pager=off -f sql/07_indices.sql
```

No Linux, acrescente `-h localhost`. No Windows, use `sql\01_esquema.sql` e defina antes o
`PGCLIENTENCODING` como acima.

Também dá para rodar de dentro do psql, um de cada vez, com `\i`:

```text
psql -U postgres -d mercearia
mercearia=# \pset pager off
mercearia=# \i sql/01_esquema.sql
mercearia=# \i sql/02_carga.sql
```

| Script               | Precisa antes | O que faz                         | Altera dados?          | A aplicação precisa?       |
|----------------------|---------------|-----------------------------------|------------------------|----------------------------|
| `01_esquema.sql`     | –             | Apaga e recria as 17 tabelas      | Sim: começa do zero    | Sim                        |
| `02_carga.sql`       | 01            | Carrega os dados (233.884 saídas) | Sim                    | Sim                        |
| `03_verificacao.sql` | 02            | 48 testes das restrições          | Não (testes desfeitos) | Não                        |
| `04_consultas.sql`   | 02            | As 24 consultas da seção 6        | Não                    | Não                        |
| `05_visoes.sql`      | 02            | As 4 visões e as roles            | Não                    | Sim (`vw_saldo_caderneta`) |
| `06_triggers.sql`    | 05            | Os 7 gatilhos e seus testes       | Não (testes desfeitos) | Sim                        |
| `07_indices.sql`     | 02            | O índice e os experimentos        | Não                    | Não, mas melhora a Q24     |

Todos podem ser executados de novo. Para voltar a base ao estado original, rode o 01 e depois
o 02 (o 01 apaga as tabelas, e com elas as visões e os gatilhos), e então 05, 06 e 07.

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

A partir da pasta raiz da entrega:

### macOS e Linux

```bash
cd app
chmod +x mvnw
./mvnw spring-boot:run
```

O `chmod` só é necessário na primeira vez, caso o zip não tenha preservado a permissão de execução.

### Windows (PowerShell ou cmd)

```powershell
cd app
.\mvnw.cmd spring-boot:run
```

Se o Maven Wrapper reclamar do Java, confira se a variável `JAVA_HOME` aponta para um JDK 17
ou superior.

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

As saídas barradas pelo banco também aparecem no console, como `ERROR`, com o lote, a quantidade, o motivo e a mensagem
do banco.

## 4. Roteiro de teste

Em **Registrar saída**, busque `leite` e teste:

| Lote escolhido              | Quantidade        | Motivo   | Resultado esperado                                                                                                    |
|-----------------------------|-------------------|----------|-----------------------------------------------------------------------------------------------------------------------|
| um lote sem a marca VENCIDO | 1                 | VENDA    | Aceita. A mensagem mostra o saldo do lote antes e depois (gatilho de baixa `trg_saida_baixa_lote`).                   |
| um lote marcado **VENCIDO** | 1                 | VENDA    | Barrada pelo gatilho `trg_saida_valida`: `RN08: lote ... está vencido; a saída só é permitida com motivo DESCARTE`.   |
| o mesmo lote vencido        | 1                 | DESCARTE | Aceita.                                                                                                               |
| um lote sem a marca VENCIDO | maior que o saldo | VENDA    | Barrada pela restrição `ck_lote_saldo` (RN01): o saldo do lote não pode ficar negativo, e a saída inteira é desfeita. |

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

- Camada de serviço (`@Service`) com `@Transactional`, necessária quando uma operação tiver mais de um comando, como o
  fiado (débito + saída).
- Validar a entrada no servidor (Bean Validation, com `@NotBlank` e `@Positive`) antes de chegar ao banco.
- Tratar erros em um único lugar (`@ControllerAdvice`).

### Segurança

- Login com Spring Security, ligando os perfis DONA e ATENDENTE às roles `r_dona` e `r_atendente` que as visões já usam.
- Conectar com um usuário do banco de privilégios mínimos em vez do `postgres`.
- Tirar a senha do repositório e usar variáveis de ambiente.

### Infraestrutura e qualidade

- Versionar o esquema com migrações (Liquibase), para recriar o banco sem depender do psql. Para isso, os scripts
  precisam de uma versão sem os comandos do psql (`\echo`, `\set`) e sem os casos de teste.
- Subir o PostgreSQL com Docker Compose.
- Testes automatizados de integração com um banco real (Testcontainers).
