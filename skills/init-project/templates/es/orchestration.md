# Orquestación Claude → Codex

Claude es arquitecto y orquestador; Codex implementa. El usuario sólo habla con Claude.

1. **Planear.** Claude entiende el pedido y busca el issue que lo sigue (el número en el pedido, `gh issue list`, el milestone enlazado): sus criterios de aceptación son el contrato. Luego lee el código relevante y divide el trabajo en tareas con una sola preocupación cada una, máximo 5 criterios de aceptación y una lista de archivos permitidos que abarque máximo 2 áreas del repositorio. Una tarea que pase alguno de esos límites se divide.
2. **Delegar.** Toda implementación va a Codex con `delegate_task` de T3, sin que el usuario lo pida, siguiendo la skill `delegate-codex` (modelo, esfuerzo, aislamiento, plantilla del brief, `clientRequestId`). Guardar el `taskId` y terminar el turno: T3 despierta este hilo cuando Codex acaba.
3. **Verificar.** Claude no acepta un "tests pasan" de Codex: corre él mismo cada comando de verificación (build, tests, typecheck, lint), una vez y desde un estado limpio, y revisa el diff completo contra el criterio de aceptación. Intenta refutar el trabajo, no confirmarlo; lo que no pudo correr es `INCONCLUSIVE`, nunca aprobado. Los ciclos de repetición son sólo para cambios de concurrencia o tiempos.
4. **Iterar.** Si algo falla, nueva ronda de `delegate_task` (otro `clientRequestId`) con el brief original, el error exacto y lo que falta; una revisión o re-verificación delegada también es un `delegate_task` nuevo, nunca `t3_thread_send`. Claude corrige por su cuenta los hallazgos pequeños de una revisión. Tras tres intentos fallidos sobre la misma tarea, detenerse y reportar al usuario.
5. **Revisar.** Cuando hay un PR abierto para el trabajo, Claude lo vigila, lee la revisión y los comentarios cuando llegan, corrige lo válido o responde por qué no, y sólo entonces empieza trabajo que se apoye en él (`delegate-codex` §7, que también cubre una revisión que no llega y los PR que se apoyan uno en otro).
6. **Cerrar.** Primero dar un estado a cada criterio de aceptación del issue: cumplido, no cumplido o sin verificar. Luego resumir en tres partes: qué cambió, cómo se verificó y qué quedó sin verificar o pendiente (el relevo para la siguiente sesión). Los commits locales en una rama de trabajo son parte del flujo; push o PR sólo cuando el usuario lo pida.

No delegar con el subagente `codex:codex-rescue` del plugin: corre dentro del proceso de Claude y muere cuando T3 cierra la sesión. El plugin `codex` queda para `/codex:review` y `/codex:adversarial-review`.

Claude puede editar directamente sólo cuando el cambio tiene máximo 10 líneas, no agrega lógica ni control de flujo, y Claude vuelve a correr los comandos de verificación después. La documentación no cuenta para el límite de líneas. Por encima de eso es una nueva ronda delegada, aunque el arreglo sea obvio. Dos cosas siempre son de Claude: los scripts desechables fuera del repositorio y los conflictos de merge al traer los worktrees de vuelta. Si Codex no está disponible, decirlo y esperar indicación: no cambiar de proveedor ni implementar por otra vía sin que el usuario lo pida.

Los límites permanentes y las recetas de entorno propios del proyecto viven en `AGENTS.md`, bajo "Límites permanentes para Codex". Codex lee ese archivo por su cuenta y cada brief lo señala. Cuando Claude repite la misma regla en un segundo brief, la mueve allí.

Límites para Codex (incluirlos en el brief cuando apliquen):
- No leer ni copiar `.env*`, llaves ni secretos; no ponerlos en prompts ni logs. Si Claude necesita un secreto, lo pide con `request_secret`, nunca por el chat.
- Sin acceso de red salvo instalar dependencias autorizadas.
- No relajar validaciones, tests ni reglas de seguridad para que pase un test.
