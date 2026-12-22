# project-bootstrap

[English](README.md)

Prepara un repositorio para trabajar con agentes. En [T3 Code](https://t3.codes), el modelo del hilo principal planea y verifica los cambios. Puedes elegir Claude, Codex o Antigravity sin reescribir la configuración del proyecto.

```
> /init-project

| Perfil    | base                                               |
| Plugins   | stripe, playwright                                 |
| Permisos  | niega leer archivos .env; pregunta antes de tocar Stripe |
| AGENTS.md | bloque de límites agregado, tu contenido intacto   |
| Scripts   | install, dev, test, typecheck, lint, build         |
```

## Instalación

Necesitas Bash, Git y [jq](https://jqlang.org) en macOS, Linux o WSL. Desde una copia de este repositorio, instala las skills para uno o varios agentes.

```bash
./install.sh --target all --link
```

Opciones de `--target` • `claude` (`~/.claude/skills`), [`codex`](https://developers.openai.com/codex/skills/) (`~/.agents/skills`), [`antigravity`](https://antigravity.google/docs/skills/) (`~/.gemini/config/skills`), `all`.

Sin opciones se copian las skills para Claude. Con `--link` siguen los cambios de esta copia. Pide al agente que ejecute `init-project`. Para usar el hook SessionStart, instala el plugin de Claude Code en lugar de las skills de Claude.

```bash
claude plugin marketplace add ivand890/project-bootstrap
claude plugin install project-bootstrap@project-bootstrap
```

Luego corre `/project-bootstrap:init-project` dentro de un proyecto, o pídele al hilo principal que «prepare este proyecto para agentes».

Los permisos de Claude Code y el hook solo se aplican en Claude. Cada agente usa su propio entorno de ejecución y sus aprobaciones. Puedes ejecutar `bash skills/init-project/scripts/doctor.sh <ruta>` desde este repositorio.

Para pasar a una versión nueva del plugin, corre `claude plugin marketplace update project-bootstrap` y `claude plugin update project-bootstrap@project-bootstrap`. Con las skills sueltas, corre `git pull` en tu copia; si no usaste `--link`, corre también `./install.sh` otra vez con el mismo `--target` y `--force`. Después corre `init-project --update` para actualizar los proyectos que ya preparaste.

## Qué hace

| Paso | Resultado |
|---|---|
| **Detecta el stack** | Lee los manifiestos de la raíz y de las carpetas de monorepo, para todos los ecosistemas de abajo. Un proyecto anidado tiene sus propios comandos salvo que la raíz lo declare como miembro de su workspace |
| **Instala plugins** | A nivel de proyecto. Los servicios comunes son automáticos; los servidores de lenguaje y el resto se sugieren |
| **Escribe permisos** | Se fusionan en `.claude/settings.json`: niega `.env`, `.env.local`, `.env.*.local` y los archivos de entorno habituales (`.env.development`, `.env.test`, `.env.staging`, `.env.production`, …) y pregunta antes de despliegues, migraciones y acciones de cobro |
| **Agrega límites** | Un bloque gestionado en `AGENTS.md`, escrito a través de symlinks, sin tocar tu contenido |
| **Genera scripts** | Comandos de instalación, dev, tests, typecheck, lint y build, para ti o para T3 Code |

### Perfiles

- **`base`** comparte los límites del proyecto en `AGENTS.md`. `CLAUDE.md` lo importa y conserva tus notas.
- **`orchestrated`** añade un bloque corto que dirige al hilo principal a `.agents/orchestration.md`. El protocolo completo y `.agents/resolve-delegate.sh` viajan con el proyecto. Un hijo sigue su encargo y nunca vuelve a delegar.

La skill elige `orchestrated` si T3 ofrece delegación a un proveedor habilitado. Al invocar el script directamente, pasa `--capabilities <archivo>` con el resultado JSON de `orchestrator_capabilities` o elige `--profile orchestrated`. Sin esa información los proyectos nuevos usan `base`. El perfil existente se conserva. Si Codex está instalado, el perfil orquestado registra la confianza del proyecto salvo con `--no-trust`.

### Migración desde 1.x

Para revisar un solo repositorio usa `bash skills/init-project/scripts/setup.sh <ruta> --update --dry-run` y quita `--dry-run` para aplicar. El proceso mueve el bloque intacto a `AGENTS.md` y copia los JSON de `.claude/` a `.agents/` sin borrar los originales. `init-project.json` pasa a `config.json`. Los archivos nuevos tienen prioridad. Si hay ediciones manuales, marcadores rotos o archivos sin gestionar en las rutas del protocolo, se detiene. Revisa el diff y versiona los archivos compartidos.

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
| `--lang en\|es` | Idioma del bloque de `AGENTS.md`. Por defecto: el del bloque existente, luego la configuración, luego tu locale |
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

Las herramientas que el stack no delata se declaran por proyecto en `.agents/config.json`:

```json
{"tools": ["ffmpeg"]}
```

## Roles de delegación

La identidad del orquestador proviene del hilo de T3. `init-project` propone modelos disponibles y solo guarda los que apruebes. Sustituye los identificadores de ejemplo por los de tu catálogo en `.agents/config.json`.

```json
{
  "delegates": {
    "implement": [
      {"provider":"codex","model":"gpt-x"},
      {"provider":"claudeAgent","model":"opus-x"},
      {"provider":"antigravity","model":"gemini-x"}
    ],
    "review": [
      {"provider":"antigravity","model":"gemini-x"},
      {"provider":"codex","model":"gpt-x"},
      {"provider":"claudeAgent","model":"opus-x"},
      {"provider":"claudeAgent","model":"sonnet-x"},
      {"provider":"antigravity","model":"sonnet-x"}
    ],
    "fallback": [{"provider":"antigravity","model":"gemini-x"},{"provider":"claudeAgent","model":"opus-x"}]
  },
  "policy": {
    "excludeOrchestrator": true,
    "excludeImplementerFromReview": true,
    "preferDifferentProvider": true
  }
}
```

Cada rol admite un destino o una lista ordenada. `mechanical` (cambios sencillos) y `review` (revisiones) heredan `implement` cuando faltan. `fallback` es opcional y requiere autorización para cambiar de destino tras dos fallos o una caída. El formato anterior `codexModel` sigue funcionando. Para agregar una opción usa `bash skills/init-project/scripts/set-delegate.sh <ruta> implement --add <proveedor> <modelo>`.

En el ejemplo, `sonnet-x` queda reservado para revisión. Si Gemini no está disponible, GPT coordina y Opus implementa, Sonnet puede revisar a través de Claude Agent. Si Sonnet participó como autor en cualquier ronda, se excluyen sus dos rutas.

Por defecto se excluye el modelo activo y, al revisar, todos los modelos que implementaron la tarea, incluso si aparecen en otro proveedor. Se prefiere un proveedor distinto y se respeta el orden dentro de cada grupo. Si falta un candidato válido, el selector devuelve `null` y código 1. El hilo solicita una decisión cuando no puede implementar. Las tareas nocturnas se detienen y lo informan.

Cada commit verificado termina con un trailer `Delegate: <proveedor>/<modelo> r<N>`: el modelo cuya ronda pasó y cuántas rondas tomó la tarea. `git log --format='%(trailers:key=Delegate,valueonly)' | grep . | sort | uniq -c` muestra cómo rinde cada modelo en tu código, que es mejor guía para llenar los roles que cualquier benchmark.

Pídele al hilo principal "haz una carrera con esta tarea" para mandar el mismo brief a dos modelos en worktrees separados y quedarte con el que pase la verificación. Cuesta dos corridas, así que sólo ocurre cuando lo pides.

## Fábrica nocturna (borrador)

Con el perfil `orchestrated`, la skill `night-factory` convierte una etiqueta en una cola de trabajo nocturno. Pídele al hilo principal "monta una fábrica nocturna en este proyecto".

Cada noche, a la hora que elijas, toma las issues con la etiqueta `nocturna`, hace que el modelo seleccionado para `implement` implemente cada una en su propio worktree, corre él mismo tus comandos de verificación, abre un pull request y atiende la revisión automática, corrigiendo los hallazgos reales hasta cinco rondas. Un pull request que sale limpio (verificación aprobada, revisión sin hallazgos, checks en verde, y la issue completa o una parte autocontenida de ella) se mergea; cualquier otro queda en borrador para ti. Después de cada merge vuelve a correr la verificación sobre la rama principal, y deja de mergear si falla. Por la mañana hay un reporte: qué se mergeó, qué te espera, qué quedó bloqueado y por qué. Si el proveedor no está disponible y el proyecto registra un rol `fallback`, la noche sigue con ese modelo; sin él, la corrida se detiene y la cola espera.

Una segunda tarea, el triage, corre a otra hora (09:00 por defecto). Lee las issues abiertas que escribiste: las que están completamente definidas, o los bugs que pudo rastrear, entran a la cola sin esperarte; las demás reciben la etiqueta `nocturna-pregunta` y un comentario con las preguntas, que el reporte repite para que respondas de una sola vez. Cada issue encolada recibe un comentario breve con lo que se va a construir, y una pasada rápida una hora antes de la corrida nocturna recoge las respuestas que diste durante el día.

Nunca sube directamente a la rama principal ni se salta la protección de ramas. Con `--no-merge` todos los pull requests quedan en borrador; con `--no-triage` etiquetas la cola tú; `merge.enabled` y `triage.enabled` hacen lo mismo desde la configuración. Para detenerla un tiempo, pídele al hilo principal que pause la fábrica nocturna: las tareas programadas se deshabilitan, no se borran. La configuración vive en `.agents/night-factory.json`:

```json
{"labels": {"queue": "nocturna", "pr": "nocturna-pr", "blocked": "nocturna-bloqueada", "question": "nocturna-pregunta"},
 "maxIssues": 2, "implementationRounds": 3,
 "merge": {"enabled": true, "method": "squash"}, "triage": {"enabled": true, "maxIssues": 20},
 "review": {"rounds": 5, "reviewer": "chatgpt-codex-connector[bot]", "request": "@codex review", "waitMinutes": 30},
 "cutoff": "07:00", "verify": ["npm test"], "rules": ["No escribir en hardware real."]}
```

Las tareas programadas abren un hilo aunque no haya nada que hacer. Con los workflows de T3 Code activados, pídele al hilo principal "lanza la fábrica nocturna con un workflow": un script revisa antes la cola, las respuestas y las issues nuevas o modificadas, y solo se abre un hilo cuando hay trabajo. Empieza en modo sombra, que registra cada decisión sin abrir nada, para que puedas comparar antes de cambiar.

La fábrica lee este archivo desde la rama principal en GitHub, así que haz commit y mergéalo antes de la primera noche. La máquina debe estar encendida, con T3 Code abierto, a las horas programadas. El protocolo es nuevo y puede cambiar.

## Issues listas para construir

En cualquier proyecto inicializado, dile al hilo principal lo que encontraste: "crea una issue para el bug donde la exportación pierde la última fila, mira `export.ts`", o "abre una issue para agregar modo oscuro en la página de ajustes". La skill `refine-issue` lee el código, rastrea el bug o aterriza la feature, revisa que no exista ya una issue que lo cubra, escribe criterios de aceptación verificables y crea la issue. No toca tu árbol de trabajo y no empieza a corregir.

Solo se detiene a preguntar cuando no puede saber a qué issue te refieres. Cualquier otra duda queda escrita en la issue bajo "Open questions" (o su equivalente en el idioma del repositorio), cada una con una respuesta propuesta, para que sigas trabajando. Con una fábrica nocturna, el triage toma la issue desde ahí: encola las que están listas y te pregunta por el resto.

## Revisión por consejo

En T3 Code, con más de un proveedor habilitado, pídele al hilo principal "que el consejo revise este spec" (o un artículo, un documento, una UI a partir de su código y capturas). La skill `council` entrega el mismo material a modelos independientes de proveedores distintos, y cada uno lo audita por su cuenta. El hilo al que se lo pediste es el mediador: verifica cada hallazgo contra el material, los une en una sola propuesta y la lleva de vuelta a los miembros hasta que la ratifican, con un máximo de tres rondas.

Recibes una lista: los cambios en los que todos están de acuerdo, los puntos que quedaron en disputa con cada posición, y los hallazgos rechazados con su razón. Los hallazgos circulan sin autor, y una objeción sin evidencia del material no cambia nada, así que los miembros se ponen de acuerdo por la evidencia y no por quién lo dijo. El consejo no toca lo que revisa; aplicar la lista es una petición aparte.

Por defecto sienta un miembro por proveedor (Claude Opus, GPT Astra en Codex, Gemini Neon), te dice cuáles antes de empezar y ofrece registrarlos al final. Por proyecto, en `.agents/council.json`:

```json
{"members": [
  {"provider": "claudeAgent", "model": "<id del modelo>"},
  {"provider": "codex", "model": "<id del modelo>", "effort": "xhigh"},
  {"provider": "antigravity", "model": "<id del modelo>"}
]}
```

Un consejo completo son hasta nueve tareas delegadas, y el material se envía al proveedor de cada miembro; si contiene secretos o datos personales, el consejo pregunta antes de enviar nada. El mediador cancela las tareas vencidas cuando T3 le devuelve el control. Pide "una ronda" cuando solo quieras las auditorías independientes y la síntesis del mediador.

## Deshacer

1. Quita el protocolo y el selector generados, la importación de Claude y la configuración que ya no uses. Borra el bloque entre los marcadores `BEGIN` y `END` de `AGENTS.md`.
2. Quita las entradas que no quieras de `.claude/settings.json`, o restáuralo con git.
3. Con el perfil `orchestrated`, borra la sección del proyecto en `~/.codex/config.toml`, y `t3.json` si se creó.
4. Borra la línea del proyecto en `~/.config/init-project/ready`.
5. Borra `.agents/config.json` y `.agents/council.json` si registraste roles de delegación o miembros del consejo. Un proyecto migrado desde 1.x conserva además los originales en `.claude/`.
6. Si hay una fábrica nocturna, pídele primero al hilo principal que la quite: eso borra las tareas programadas, el workflow de T3 si lo configuraste, y `.agents/night-factory.json`. Las cuatro etiquetas se quedan en GitHub; bórralas allí si no las quieres.

Para quitar el plugin: `claude plugin uninstall project-bootstrap@project-bootstrap`. Si instalaste las skills sueltas, borra sus carpetas de los directorios de `--target` que aparecen en Instalación.

## Más información

[SECURITY.md](SECURITY.md) explica qué escribe y sus límites. [CONTRIBUTING.md](CONTRIBUTING.md) muestra cómo agregar un stack o una integración; la mayoría requiere un solo archivo pequeño.

## Licencia

[MIT](LICENSE)
