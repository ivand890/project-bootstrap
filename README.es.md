# project-bootstrap

[English](README.md)

Prepara cualquier repositorio para trabajar con agentes de IA en un solo comando. `project-bootstrap` es un plugin de [Claude Code](https://code.claude.com) que detecta tu stack y configura plugins, permisos seguros, límites para los agentes y scripts del proyecto. Todo es idempotente, y te muestra un plan antes de cambiar nada.

```
> /init-project

| Perfil    | base                                               |
| Plugins   | stripe, playwright                                 |
| Permisos  | niega leer archivos .env; pregunta antes de tocar Stripe |
| CLAUDE.md | bloque de límites agregado, tu contenido intacto   |
| Scripts   | install, dev, test, typecheck, lint, build         |
```

## Instalación

Requiere Claude Code, `bash`, `git` y [`jq`](https://jqlang.org). Funciona en macOS, Linux y WSL.

```bash
claude plugin marketplace add ivand890/project-bootstrap
claude plugin install project-bootstrap@project-bootstrap
```

Luego corre `/project-bootstrap:init-project` dentro de un proyecto, o pídele a Claude que «prepare este proyecto para agentes».

Para pasar a una versión nueva, corre `claude plugin marketplace update project-bootstrap` y `claude plugin update project-bootstrap@project-bootstrap`, y luego `/project-bootstrap:init-project --update` para actualizar los proyectos que ya preparaste.

¿Prefieres skills sueltas? Clona este repo y corre `./install.sh` (con `--link` para seguir `git pull`). Esta vía no incluye la revisión de SessionStart.

## Qué hace

| Paso | Resultado |
|---|---|
| **Detecta el stack** | Lee los manifiestos de la raíz y de las carpetas de monorepo, para todos los ecosistemas de abajo. Un proyecto anidado tiene sus propios comandos salvo que la raíz lo declare como miembro de su workspace |
| **Instala plugins** | A nivel de proyecto. Los servicios comunes son automáticos; los servidores de lenguaje y el resto se sugieren |
| **Escribe permisos** | Se fusionan en `.claude/settings.json`: niega `.env`, `.env.local`, `.env.*.local` y los archivos de entorno habituales (`.env.development`, `.env.test`, `.env.staging`, `.env.production`, …) y pregunta antes de despliegues, migraciones y acciones de cobro |
| **Agrega límites** | Un bloque gestionado en `CLAUDE.md`, escrito a través de symlinks, sin tocar tu contenido |
| **Genera scripts** | Comandos de instalación, dev, tests, typecheck, lint y build, para ti o para T3 Code |

### Perfiles

- **`base`**: todo lo anterior. Para cualquier usuario de Claude Code.
- **`orchestrated`**: agrega el flujo donde Claude planea y verifica mientras Codex implementa, a través de [T3 Code](https://t3.codes). También marca el proyecto como trusted en Codex, lo registra en T3 y usa la skill incluida `delegate`. Con más proveedores habilitados en T3, otros modelos pueden tomar parte del trabajo (ver [Roles de delegación](#roles-de-delegación)).

El perfil se elige solo: `orchestrated` si T3 y Codex están en la máquina; si no, `base`. Puedes forzarlo con `--profile`.

### Stacks compatibles

| Ecosistema | Se detecta por | Instalación |
|---|---|---|
| JavaScript / TypeScript | `package.json`, `packageManager`, lockfiles | npm, pnpm, Yarn (clásico y moderno), Bun |
| Deno | `deno.json`, `deno.jsonc` | `deno install` |
| Python | `pyproject.toml`, `requirements.txt`, `Pipfile`, `setup.py` | uv, Poetry, PDM, Pipenv, pip + venv |
| Rust | `Cargo.toml` | `cargo fetch` |
| Go | `go.mod` | `go mod download` |
| Ruby | `Gemfile` | `bundle install` |
| PHP | `composer.json` | `composer install` |
| Java / Kotlin | `gradlew`, `build.gradle(.kts)`, `pom.xml` | Gradle, Maven |
| .NET | `*.sln`, `*.csproj`, `*.fsproj` | `dotnet restore` |
| Swift | `Package.swift` | `swift package resolve` |
| Elixir | `mix.exs` | `mix deps.get` |
| Dart / Flutter | `pubspec.yaml` | `dart pub get`, `flutter pub get` |
| Cualquier otro | `Makefile`, `justfile` | objetivos `setup`, `bootstrap` o `deps` |

Integraciones:
- **Automáticas:** Supabase, Stripe, Vercel, Convex, Playwright.
- **Sugeridas:** Terraform, Cloudflare, Firebase, Prisma, Expo, Sentry y servidores de lenguaje. Sus permisos y límites se aplican al detectarlas; el plugin se instala con `--with <id>`.

## Opciones

| Opción | Efecto |
|---|---|
| `--with a,b` / `--without a,b` | Agrega u omite integraciones. `--with` también acepta cualquier id de plugin (`nombre@marketplace`). `--without` pone en `false` un plugin que una ejecución anterior habilitó; sus reglas de permisos se quedan |
| `--profile auto\|orchestrated\|base` | Elige el perfil |
| `--lang en\|es` | Idioma del bloque de `CLAUDE.md`. Por defecto: el del bloque existente, luego la configuración, luego tu locale |
| `--no-trust` | No toca la confianza de Codex |
| `--dry-run` | Muestra el plan y no escribe nada |
| `--force` | Reemplaza un bloque editado a mano |
| `--yes` | Omite la confirmación |
| `--update` | Actualiza los proyectos ya inicializados |

Configuración opcional en `~/.config/init-project/config.json`:

```json
{"lang": "es", "assumeYes": false, "autoUpdate": false}
```

`autoUpdate` actualiza todos los proyectos inicializados cada vez que carga la skill. Viene apagado porque edita otros repositorios, aunque nunca hace commit y pospone los que están en una rama de trabajo.

Las herramientas que el stack no delata se declaran por proyecto en `.claude/init-project.json`:

```json
{"tools": ["ffmpeg"]}
```

## Roles de delegación

Con el perfil `orchestrated`, Codex implementa por defecto. Cuando T3 Code tiene más proveedores habilitados (Gemini a través de Antigravity, por ejemplo), cada rol puede ir a un modelo distinto. `init-project` propone una configuración por defecto y la registra en `.claude/init-project.json` sólo cuando dices que sí, con lo que cambies: GPT Sol en Codex implementa; GPT Sol, Gemini Neon y Claude Opus revisan, en ese orden; Gemini Argon es el respaldo. Cada uno en la versión más nueva que ofrezcan tus proveedores, y un proveedor que no tienes habilitado se omite.

```json
{"tools": ["ffmpeg"],
 "delegates": {
   "implement":  {"provider": "codex", "model": "<id del modelo>"},
   "review":     [{"provider": "antigravity", "model": "<id del modelo>"}, {"provider": "claudeAgent", "model": "<id del modelo>"}],
   "mechanical": {"provider": "antigravity", "model": "<id del modelo>"},
   "fallback":   {"provider": "antigravity", "model": "<id del modelo>"}
 }}
```

| Rol | Qué recibe | Si no está definido |
|---|---|---|
| `implement` | Toda tarea de implementación | Claude te pregunta |
| `review` | La revisión de los diffs de alto riesgo (seguridad, auth, dinero, migraciones, concurrencia) por un modelo que no los escribió, antes del commit | Sólo hay revisión cuando la pides |
| `mechanical` | Renombres, textos, tests simples, configuración | `implement` |
| `fallback` | La tercera ronda de una tarea que falló dos veces, y todo el trabajo cuando el primer proveedor no está disponible | Claude se detiene y te avisa |

`review` y `fallback` aceptan un modelo o una lista en orden de preferencia. De una lista, Claude elige para cada tarea el primer revisor que no escribió nada de ella, en otro proveedor cuando lo hay: si implementó Neon, revisa Sol u Opus. `implement` y `mechanical` aceptan un solo modelo.

Sólo `implement` es obligatorio, y un archivo que sólo tiene el antiguo `"codexModel": "<id del modelo>"` sigue funcionando. Al empezar una sesión Claude te dice a qué modelo quedó asignado cada rol, y no usa ningún proveedor que el archivo no nombre.

Cada commit verificado termina con un trailer `Delegate: <proveedor>/<modelo> r<N>`: el modelo cuya ronda pasó y cuántas rondas tomó la tarea. `git log --format='%(trailers:key=Delegate,valueonly)' | grep . | sort | uniq -c` muestra cómo rinde cada modelo en tu código, que es mejor guía para llenar los roles que cualquier benchmark.

Pídele a Claude "haz una carrera con esta tarea" para mandar el mismo brief a dos modelos en worktrees separados y quedarte con el que pase la verificación. Cuesta dos corridas, así que sólo ocurre cuando lo pides.

## Fábrica nocturna (borrador)

Con el perfil `orchestrated`, la skill `night-factory` convierte una etiqueta en una cola de trabajo nocturno. Pídele a Claude "monta una fábrica nocturna en este proyecto".

Cada noche, a la hora que elijas, toma las issues con la etiqueta `nocturna`, hace que Codex (o el modelo del rol `implement`) implemente cada una en su propio worktree, corre él mismo tus comandos de verificación, abre un pull request y atiende la revisión automática, corrigiendo los hallazgos reales hasta cinco rondas. Un pull request que sale limpio (verificación aprobada, revisión sin hallazgos, checks en verde, y la issue completa o una parte autocontenida de ella) se mergea; cualquier otro queda en borrador para ti. Después de cada merge vuelve a correr la verificación sobre la rama principal, y deja de mergear si falla. Por la mañana hay un reporte: qué se mergeó, qué te espera, qué quedó bloqueado y por qué. Si el proveedor no está disponible y el proyecto registra un rol `fallback`, la noche sigue con ese modelo; sin él, la corrida se detiene y la cola espera.

Una segunda tarea, el triage, corre a otra hora (09:00 por defecto). Lee las issues abiertas que escribiste: las que están completamente definidas, o los bugs que pudo rastrear, entran a la cola sin esperarte; las demás reciben la etiqueta `nocturna-pregunta` y un comentario con las preguntas, que el reporte repite para que respondas de una sola vez. Cada issue encolada recibe un comentario breve con lo que se va a construir, y una pasada rápida una hora antes de la corrida nocturna recoge las respuestas que diste durante el día.

Nunca sube directamente a la rama principal ni se salta la protección de ramas. Con `--no-merge` todos los pull requests quedan en borrador; con `--no-triage` etiquetas la cola tú; `merge.enabled` y `triage.enabled` hacen lo mismo desde la configuración. Para detenerla un tiempo, pídele a Claude que pause la fábrica nocturna: las tareas programadas se deshabilitan, no se borran. La configuración vive en `.claude/night-factory.json`:

```json
{"labels": {"queue": "nocturna", "pr": "nocturna-pr", "blocked": "nocturna-bloqueada", "question": "nocturna-pregunta"},
 "maxIssues": 2, "implementationRounds": 3,
 "merge": {"enabled": true, "method": "squash"}, "triage": {"enabled": true, "maxIssues": 20},
 "review": {"rounds": 5, "reviewer": "chatgpt-codex-connector[bot]", "request": "@codex review", "waitMinutes": 30},
 "cutoff": "07:00", "verify": ["npm test"], "rules": ["No escribir en hardware real."]}
```

Las tareas programadas leen este archivo desde la rama principal en GitHub, así que haz commit y mergéalo antes de la primera noche. La máquina debe estar encendida, con T3 Code abierto, a las horas programadas. El protocolo es nuevo y puede cambiar.

## Issues listas para construir

En cualquier proyecto inicializado, dile a Claude lo que encontraste: "crea una issue para el bug donde la exportación pierde la última fila, mira `export.ts`", o "abre una issue para agregar modo oscuro en la página de ajustes". La skill `refine-issue` lee el código, rastrea el bug o aterriza la feature, revisa que no exista ya una issue que lo cubra, escribe criterios de aceptación verificables y crea la issue. No toca tu árbol de trabajo y no empieza a corregir.

Solo se detiene a preguntar cuando no puede saber a qué issue te refieres. Cualquier otra duda queda escrita en la issue bajo "Open questions" (o su equivalente en el idioma del repositorio), cada una con una respuesta propuesta, para que sigas trabajando. Con una fábrica nocturna, el triage toma la issue desde ahí: encola las que están listas y te pregunta por el resto.

## Revisión por consejo

En T3 Code, con más de un proveedor habilitado, pídele a Claude "que el consejo revise este spec" (o un artículo, un documento, una UI a partir de su código y capturas). La skill `council` entrega el mismo material a modelos independientes de proveedores distintos, y cada uno lo audita por su cuenta. El hilo al que se lo pediste es el mediador: verifica cada hallazgo contra el material, los une en una sola propuesta y la lleva de vuelta a los miembros hasta que la ratifican, con un máximo de tres rondas.

Recibes una lista: los cambios en los que todos están de acuerdo, los puntos que quedaron en disputa con cada posición, y los hallazgos rechazados con su razón. Los hallazgos circulan sin autor, y una objeción sin evidencia del material no cambia nada, así que los miembros se ponen de acuerdo por la evidencia y no por quién lo dijo. El consejo no toca lo que revisa; aplicar la lista es una petición aparte.

Por defecto sienta un miembro por proveedor (Claude Opus, GPT Astra en Codex, Gemini Neon), te dice cuáles antes de empezar y ofrece registrarlos al final. Por proyecto, en `.claude/council.json`:

```json
{"members": [
  {"provider": "claudeAgent", "model": "<id del modelo>"},
  {"provider": "codex", "model": "<id del modelo>", "effort": "xhigh"},
  {"provider": "antigravity", "model": "<id del modelo>"}
]}
```

Un consejo completo son hasta nueve tareas delegadas, y el material se envía al proveedor de cada miembro; si contiene secretos o datos personales, el consejo pregunta antes de enviar nada. Un miembro que se cuelga se cancela al vencer un plazo, así que un consejo siempre termina con un reporte. Pide "una ronda" cuando solo quieras las auditorías independientes y la síntesis del mediador.

## Deshacer

1. Borra el bloque entre los marcadores `BEGIN` y `END` de `CLAUDE.md`.
2. Quita las entradas que no quieras de `.claude/settings.json`, o restáuralo con git.
3. Con el perfil `orchestrated`, borra la sección del proyecto en `~/.codex/config.toml`, y `t3.json` si se creó.
4. Borra la línea del proyecto en `~/.config/init-project/ready`.
5. Borra `.claude/init-project.json` y `.claude/council.json` si registraste roles de delegación o miembros del consejo.
6. Si hay una fábrica nocturna, pídele primero a Claude que la quite: eso borra las tareas programadas y `.claude/night-factory.json`. Las cuatro etiquetas se quedan en GitHub; bórralas allí si no las quieres.

Para quitar el plugin: `claude plugin uninstall project-bootstrap@project-bootstrap`.

## Más información

[SECURITY.md](SECURITY.md) explica qué escribe y sus límites. [CONTRIBUTING.md](CONTRIBUTING.md) muestra cómo agregar un stack o una integración; la mayoría requiere un solo archivo pequeño.

## Licencia

[MIT](LICENSE)
