# API JSON do Ponto — Referência da API

> **FONTE CANÔNICA** desta doc (a API é definida AQUI, no servidor). Os
> consumidores — `ponto-cli` e `ponto-extension` — mantêm cópias sincronizadas
> em `docs/api.md`; ao mudar um endpoint JSON, atualizar ESTA e replicar nos
> dois (não há geração automática).

> Fontes no código: `app/models/access_token.rb`, `app/controllers/concerns/
> authentication.rb`, `config/routes.rb`, views `*.json.jbuilder`,
> `db/schema.rb`.

> **Histórico**: os gaps de Bearer identificados em 07/07 (archival HTML-only
> e export fora do gate) foram RESOLVIDOS no app no mesmo dia. O gate aceita
> json|csv|xlsx e os 4 archivals respondem JSON — cobertos por
> `test/integration/bearer_archivals_and_exports_test.rb`.

## 1. Autenticação

Bearer token no header, em requests JSON:

```
Authorization: Bearer <token>
Accept: application/json
Content-Type: application/json   # em POST/PATCH com body
```

A auth Bearer é tentada quando (`authentication.rb:110–117`): o formato do
request é **json, csv ou xlsx** (csv/xlsx pro export) **e** o header
`Authorization` contém `"Bearer"`. CSRF é dispensado para Bearer
(`request_forgery_protection.rb:22`).

### Modelo `AccessToken` (`app/models/access_token.rb`)

| Campo | Tipo | Descrição |
|---|---|---|
| `token` | string | Opaco (`has_secure_token`), exibido uma única vez na criação |
| `permission` | `"read"` \| `"write"` | GET/HEAD passam com qualquer um; escrita exige `"write"` |
| `label` | string\|null | Nome dado pelo usuário |
| `last_used_at` | datetime\|null | Atualizado a cada request autenticado |

Token `read` tentando escrita → **401** (sem mensagem de escopo). Tokens são
gerados na tela **Preferências → Extensão & CLI** (`/preferences`); o valor em
claro aparece uma única vez.

### Respostas de auth

| Situação | HTTP | Body |
|---|---|---|
| Sem/inválido token | 401 | `{"error": "unauthorized"}` |
| Token `read` em escrita | 401 | `{"error": "unauthorized"}` |
| Usuário suspenso | 403 | `{"error": "account suspended"}` |
| Policy negada | 403 | `{"error": "forbidden"}` |
| Recurso alheio | 404 | (padrão Rails) |

## 2. Convenções gerais

- **Timestamps** de saída: ISO 8601 UTC (`"2026-07-06T14:30:00.000Z"`).
- **Timestamps de entrada** (`started_at`, `ended_at`, `split.cut`): sem
  offset ⇒ interpretados no **fuso do usuário** (Preferências, default
  `America/Sao_Paulo`); com offset/Z ⇒ literal
  (`time_entries_controller.rb:125–128`). **O CLI deve sempre enviar offset
  explícito.**
- **Dinheiro**: sempre `rate_cents` (int) + `currency` (ISO 4217). `null` =
  sem taxa. No body de escrita, enviar `rate_cents` (não `rate`, que é o
  writer do form HTML com parse pt-BR).
- **Erros**: dois formatos — singular `{"error": "..."}` (auth, 409, 404) e
  validação `{"errors": ["...", ...]}` (422). Sem envelope extra.
- **Ordenação**: catálogo por `name_normalized ASC`; entries por
  `started_at DESC`.
- **Paginação**: TODO endpoint de coleção é paginado (LIMIT/OFFSET no SQL) —
  sem isso um histórico grande puxava o array inteiro numa request só. O corpo
  segue **array puro** (sem envelope); os metadados vão nos **headers**:
  - Params: `?page=` (default `1`) e `?limit=` (default `50`, teto `100` —
    valores acima são clampeados no teto).
  - Headers de resposta: `X-Total-Count`, `X-Total-Pages`, `X-Page`,
    `X-Per-Page`, e `X-Next-Page`/`X-Prev-Page` quando existem.
  - Percorrer tudo = seguir `X-Next-Page` até ele sumir. Aplica-se a
    `/time_entries` e ao catálogo (`/clients`, `/projects`,
    `/projects/:id/tasks`, `/tags`).

## 3. Timer (resource singular)

Invariante: no máximo 1 timer por **cliente** (sem projeto e projeto sem cliente
contam como um só). Clientes diferentes podem rodar em paralelo.

### `GET /timer`

200 com o entry rodando (o mais recente, se houver vários), ou `null` (literal) se
não houver. Todos: `GET /time_entries?running=true`.

```json
{
  "id": 42, "project_id": 7, "task_id": null,
  "description": "ingress migration",
  "started_at": "2026-07-06T14:30:00.000Z", "ended_at": null,
  "rate_cents": 15000, "currency": "BRL", "billable": true,
  "duration_seconds": null, "billable_amount_cents": null
}
```

`duration_seconds`/`billable_amount_cents` são sempre `null` com timer rodando.

### `POST /timer`

Body (tudo opcional): `{"timer": {"project_id": 7, "task_id": 3, "description": "..."}}`

- **`project_id` AUSENTE** da chave `timer` (ou chave `timer` omitida) ⇒
  servidor aplica o **projeto padrão ativo** do usuário
  (`timers_controller.rb:33–36`). **`project_id: null` explícito** ⇒ sem
  projeto. O CLI usa isso: sem `--project`, omitir a chave.
- `task_id` deve pertencer ao projeto.
- Snapshot: servidor congela `rate_cents`/`currency` da `effective_rate` do
  projeto; `billable` default `true` (sempre, com ou sem rate). `timer_params` só
  aceita `project_id`, `task_id`, `description`.

| Situação | HTTP | Body |
|---|---|---|
| Sucesso | 201 | entry completo |
| Timer do mesmo cliente já rodando (inclusive race no índice) | 409 | `{"error": "timer is already running"}` |
| Validação | 422 | `{"errors": [...]}` |

### `DELETE /timer?id=42`

`id` é opcional com um timer só e obrigatório com mais de um.

| Situação | HTTP | Body |
|---|---|---|
| Parado com duração > 0 | 200 | entry completo finalizado |
| Duração = 0 (entry destruído) | 204 | — |
| Sem timer (ou `id` não está rodando) | 404 | `{"error": "timer not found"}` |
| Mais de um rodando e sem `id` | 409 | `{"error": "more than one timer is running, pass the id of the one to stop"}` |

## 4. Time Entries

### Shape (`time_entries/_time_entry.json.jbuilder`)

```jsonc
{
  "id": 43,
  "project_id": 7,            // ou null
  "task_id": null,
  "description": "code review",
  "started_at": "2026-07-06T09:00:00.000Z",
  "ended_at": "2026-07-06T10:30:00.000Z",   // null = rodando
  "rate_cents": 15000,        // snapshot congelado na criação
  "currency": "BRL",          // snapshot
  "billable": true,
  "duration_seconds": 5400,          // null se rodando
  "billable_amount_cents": 22500,    // null se rodando, não-billable ou sem rate
  "tag_ids": [5, 1],                 // ordenados por nome normalizado
  "tags": [                          // id + name, mesma ordem de tag_ids
    {"id": 5, "name": "backend"},
    {"id": 1, "name": "urgente"}
  ]
}
```

`billable_amount_cents = round_half_up(rate_cents × duration_seconds / 3600)`
(`time_entry.rb:43–47,184–186`). Snapshot NÃO retroage quando a rate do
projeto/cliente muda; é re-congelado se `project_id` mudar num update
(`time_entry.rb:162–172`).

### Endpoints

- **`GET /time_entries`** → 200, array `started_at DESC`, **paginado**
  (`?page=`/`?limit=`, headers `X-*` — ver §2 Paginação). Inclui o timer
  rodando.
  - **Filtro por intervalo** (opcional, combinável), por `started_at`,
    aplicado no SQL antes da paginação (o `X-Total-Count` já reflete a janela):
    - `?since=` — ISO 8601. Retorna entries com `started_at >= since`
      (**início inclusivo**).
    - `?until=` — ISO 8601. Retorna entries com `started_at < until`
      (**fim EXCLUSIVO** — a fronteira do próximo período, ex. a próxima
      segunda 00:00, não entra).
    - O offset do ISO 8601 é respeitado; a comparação é em UTC. Exija hora
      completa com offset/`Z` (`2026-07-06T00:00:00-03:00`); só-data
      (`2026-07-06`) é rejeitada.
    - Valor não-parseável em `since`/`until` → **400** `{"error": "invalid
      since timestamp"}` (não 500): um timestamp malformado é bug do cliente,
      falha visível em vez de devolver a janela errada em silêncio.
    - Sem os params, o comportamento é inalterado.
- **`GET /time_entries/:id`** → 200 | 404.
- **`POST /time_entries`** (entry manual) → 201 | 422. Body:

  ```json
  {"time_entry": {
    "project_id": 7, "task_id": 3, "description": "code review",
    "started_at": "2026-07-06T09:00:00-03:00",
    "ended_at": "2026-07-06T10:30:00-03:00",
    "billable": true, "tag_ids": [1, 5], "new_tag_names": ["nova-tag"]
  }}
  ```

  `started_at` obrigatório; `ended_at` omitido cria timer rodando; `billable`
  omitido deriva do projeto; `new_tag_names` cria/acha tags por nome
  normalizado. Validações (422): `ended_at` > `started_at`; sem sobreposição
  com entry finalizado; `task_id` exige `project_id` e mesmo projeto;
  `tag_ids` só do próprio usuário.
- **`PATCH /time_entries/:id`** → 200 | 422 | 404. Mesmos campos; **`ended_at`
  é silenciosamente ignorado em timer rodando** (parar = `DELETE /timer`).
  Mudar `project_id` re-congela a rate.
- **`DELETE /time_entries/:id`** → 204.
- **`POST /time_entries/:id/split`** → 204 | 422. Body
  `{"split": {"cut": "..."}}`; corte estritamente entre started/ended; só em
  entry finalizado. Re-buscar entries depois (não retorna os resultantes).
- **`POST /time_entries/:id/duplicate`** → 201 (novo timer copiando
  project/task/description/billable) | 409 se timer rodando | 422. Body vazio.
  É o "resume" do Toggl.

## 5. Clients

Shape: `{id, name, rate_cents, currency, note, archived_at, created_at, updated_at}`.

- **`GET /clients`** → 200. Params: `archived` (presente ⇒ lista arquivados),
  `q` (busca por nome normalizada).
- **`GET /clients/:id`** → 200 | 404.
- **`POST /clients`** → 201 | 422. Body: `{"client": {"name": "Acme",
  "currency": "BRL", "rate_cents": 15000, "note": "..."}}`. `name` e
  `currency` obrigatórios; nome único por usuário (inclui arquivados,
  normalizado).
- **`PATCH /clients/:id`** → 200 | 422.
- **`DELETE /clients/:id`** → 204 | 422 se tiver projetos
  (`restrict_with_error`).
- **Archival**: `POST /…/:id/archival` arquiva, `DELETE` desarquiva — ambos
  respondem 200 com o JSON do recurso atualizado (mesmo shape do show).
  Token `read` → 401; recurso alheio → 404. Idempotentes.

## 5b. Despesas repassadas (Q81)

Valores fixos que o cliente paga todo mês (ex.: uma assinatura). A **regra**
(`RecurringExpense`) vive sob o cliente; no último dia de cada mês (fuso do user)
um job gera a **despesa** do mês (`Expense`) na moeda do cliente, convertida pela
cotação do BCE do dia (Frankfurter) e congelada. Despesas entram nos totais e no
export do relatório, nunca no tempo.

Regra — shape: `{id, client_id, description, amount_cents, currency,
generated_through, created_at, updated_at}`. `currency` é a moeda da ORIGEM (ex.:
`USD`); `generated_through` = último fim de mês já gerado (só avança; a regra
nunca retroage).

- **`GET /clients/:client_id/recurring_expenses`** → 200 (array).
- **`POST /clients/:client_id/recurring_expenses`** → 201 | 422. Body:
  `{"recurring_expense": {"description": "Claude", "amount_cents": 10000,
  "currency": "USD"}}`.
- **`PATCH /recurring_expenses/:id`** → 200 | 422. Vale dos próximos meses em
  diante.
- **`DELETE /recurring_expenses/:id`** → 204. As despesas já geradas ficam
  (`recurring_expense_id` vira `null`).

Despesa — shape: `{id, client_id, recurring_expense_id, description, spent_on,
amount_cents, currency, source_amount_cents, source_currency, exchange_rate,
created_at, updated_at}`. `amount_cents` `null` = conversão **pendente** (a
cotação falhou; o job tenta de novo a cada hora). `exchange_rate` é string
decimal (`"0.91794"`) ou `null` (mesma moeda, ou valor corrigido à mão).

- **`GET /expenses`** → 200 (paginado). Params: `client_id`, `from`/`to`
  (`YYYY-MM-DD`, sobre `spent_on`).
- **`GET /expenses/:id`** → 200 | 404.
- **`PATCH /expenses/:id`** → 200 | 422. Body: `{"expense": {"amount_cents":
  9250, "description": "..."}}`. Mudar o valor descarta a `exchange_rate`.
- **`DELETE /expenses/:id`** → 204. Pula o mês: a regra não recria.
- Não há `POST /expenses`: despesas nascem só pela regra.

## 6. Projects

Shape (`projects/_project.json.jbuilder`):

```jsonc
{
  "id": 7, "name": "Kubernetes homelab", "color": "#1e66f5",
  "client_id": 1,
  "rate_cents": null,              // override próprio; null = herda do cliente
  "archived_at": null, "created_at": "...", "updated_at": "...",
  "default": true,                 // projeto padrão do usuário
  "currency": "BRL",               // = effective_currency
  "effective_rate_cents": 15000,   // override do projeto OU rate do cliente
  "effective_currency": "BRL"
}
```

Cascata (`project.rb:61–80`): `effective_rate_cents` = projeto ?? cliente;
`effective_currency` = currency do cliente ?? `"BRL"` (se houver rate) ?? null.

- **`GET /projects`** → 200. Params: `archived`, `q`, `client_id`.
- **`GET /projects/:id`** → 200 com **`tasks` ativas aninhadas** | 404.
- **`POST /projects`** → 201 | 422. Body: `{"project": {"name": "...",
  "client_id": 1, "color": "#1e66f5", "rate_cents": null}}`. `name`
  obrigatório/único; `color` omitida ⇒ servidor escolhe a menos usada da
  paleta de 12.
- **`PATCH /projects/:id`** → 200 | 422.
- **`DELETE /projects/:id`** → 204 (tasks cascateiam).
- **`POST /projects/:id/default`** → 201 `{"default_project_id": 7}`.
- **`DELETE /projects/:id/default`** → 204 (idempotente).
- **Archival**: `POST /…/:id/archival` arquiva, `DELETE` desarquiva — ambos
  respondem 200 com o JSON do recurso atualizado (mesmo shape do show).
  Token `read` → 401; recurso alheio → 404. Idempotentes.

## 7. Tasks (aninhadas em project; shallow p/ show/update/destroy)

Shape: `{id, name, project_id, archived_at, created_at, updated_at}`.

- **`GET /projects/:project_id/tasks`** → 200 (ativas).
- **`GET /tasks/:id`** → 200 | 404.
- **`POST /projects/:project_id/tasks`** → 201 | 422. Body:
  `{"task": {"name": "Infra"}}`. Nome único por PROJETO (inclui arquivadas).
- **`PATCH /tasks/:id`** → 200 | 422.
- **`DELETE /tasks/:id`** → 204.
- **Archival**: `POST /…/:id/archival` arquiva, `DELETE` desarquiva — ambos
  respondem 200 com o JSON do recurso atualizado (mesmo shape do show).
  Token `read` → 401; recurso alheio → 404. Idempotentes.

## 8. Tags

Shape: `{id, name, archived_at, created_at, updated_at}`.

- **`GET /tags`** → 200. Params: `archived`, `q`.
- **`GET /tags/:id`** → 200 | 404.
- **`POST /tags`** → 201 | 422. Body: `{"tag": {"name": "backend"}}`.
- **`PATCH /tags/:id`** → 200 | 422.
- **`DELETE /tags/:id`** → 204 | 422 se em uso (`restrict_with_error`).
- **Archival**: `POST /…/:id/archival` arquiva, `DELETE` desarquiva — ambos
  respondem 200 com o JSON do recurso atualizado (mesmo shape do show).
  Token `read` → 401; recurso alheio → 404. Idempotentes.

## 9. Reports e Export

Report é PORO + tela HTML — **sem endpoint JSON de report**. O download do
export **funciona via Bearer** (o gate aceita csv/xlsx; token `read` basta —
é GET): `GET /reports/export.xlsx|.csv` → 200 com o arquivo
(`Content-Disposition: attachment; filename="ponto-report-…"`); token
inválido → 401. Params: `period`
(`today|week|month|year|last_month|last_year|custom`, default `month`),
`from`/`to` (`YYYY-MM-DD`, com `custom`), `client_ids[]`/`project_ids[]`/
`task_ids[]`/`tag_ids[]` (aceitam `"none"`), `billable`, `description`,
`group_by`/`group_by_2` (`project|client|task|tag|description`),
`rounding=on` + `rounding_block` (`5|15|30`) + `rounding_direction`
(`nearest|up|down`), `export_locale` (`pt-BR|en`). Só entries finalizados
entram (`report.rb:52–57`). Despesas do período (§5b) vêm no fim, uma linha
cada (cliente, descrição, data, valor; pendente = valor em branco); só o filtro
de cliente as mantém — filtro de projeto/tarefa/tag/descrição ou
`billable=false` as tira.

## 9b. Preferências do usuário

`GET /preferences.json` → 200. As preferências do usuário autenticado (Bearer;
token `read` basta — é GET), pra espelhar a config sem uma tela dedicada. Só
escalares:

```jsonc
{
  "locale": "pt-BR",          // null | "pt-BR" | "en"
  "theme": "system",          // "system" | "light" | "dark"
  "accent": "teal",           // cor de acento (6 opções Catppuccin)
  "time_zone": "America/Sao_Paulo",
  "export_locale": null       // null | "pt-BR" | "en"
}
```

(`preferences_controller.rb#show` + `preferences/show.json.jbuilder`.) A
atualização segue só-web (form HTML) — sem PATCH JSON destas preferências.

## 10. Regras de domínio que o CLI respeita

- **Timer único**: tratar 409 graciosamente (mostrar o timer corrente).
- **Default project**: sem `--project` ⇒ OMITIR a chave `project_id` do POST
  /timer (servidor aplica o default). "Sem projeto" explícito ⇒
  `project_id: null`.
- **Fuso**: sempre enviar timestamps com offset explícito.
- **Sobreposição**: entries finalizados não se sobrepõem ⇒ 422 com o
  intervalo conflitante.
- **Delete vs archive**: Client/Tag têm delete bloqueado se em uso (422);
  Project/Task/Entry deletam sempre. Arquivar é o caminho seguro pra
  recurso com histórico.
- **Unicidade de nomes** (via `name_normalized`, sem acento/lowercase):
  clients/projects/tags por usuário; tasks por projeto.

## 11. Mapa de rotas JSON

| Método | Path | JSON? |
|---|---|---|
| GET / POST / DELETE | `/timer` | sim |
| GET / POST | `/time_entries` | sim |
| GET / PATCH / DELETE | `/time_entries/:id` | sim |
| POST | `/time_entries/:id/split` | sim (204) |
| POST | `/time_entries/:id/duplicate` | sim (201) |
| GET / POST | `/clients` · `/projects` · `/tags` | sim |
| GET / PATCH / DELETE | `/clients/:id` · `/projects/:id` · `/tags/:id` | sim |
| POST / DELETE | `/projects/:id/default` | sim |
| GET / POST | `/projects/:project_id/tasks` | sim |
| GET / PATCH / DELETE | `/tasks/:id` | sim |
| POST / DELETE | `/clients/:id/archival` · `/projects/:id/archival` · `/tasks/:task_id/archival` · `/tags/:id/archival` | sim (200, recurso atualizado) |
| GET / POST | `/clients/:client_id/recurring_expenses` | sim |
| PATCH / DELETE | `/recurring_expenses/:id` | sim |
| GET | `/expenses` | sim (paginado) |
| GET / PATCH / DELETE | `/expenses/:id` | sim |
| GET | `/preferences` | sim (só show; preferências do user) |
| GET | `/reports/export.xlsx\|.csv` | sim (arquivo) |
| GET | `/reports` | **não** (HTML) |
| GET | `/reports/export.{xlsx,csv}` | sim — download de arquivo via Bearer |

## 12. Exemplos

```bash
# Iniciar timer com projeto padrão do usuário
curl -s -X POST https://ponto.example.com/timer \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -d '{"timer": {"description": "ingress migration"}}'
# → 201 entry | 409 {"error": "timer is already running"}

# Parar
curl -s -X DELETE https://ponto.example.com/timer \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json"
# → 200 entry | 204 (duração 0) | 404 {"error": "timer not found"}

# Projetos ativos com busca
curl -s "https://ponto.example.com/projects.json?q=kube" \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json"

# Entry manual com tag inline
curl -s -X POST https://ponto.example.com/time_entries \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -d '{"time_entry": {"project_id": 7, "description": "code review",
       "started_at": "2026-07-06T09:00:00-03:00",
       "ended_at": "2026-07-06T10:30:00-03:00",
       "tag_ids": [1], "new_tag_names": ["sprint-42"]}}'
```
