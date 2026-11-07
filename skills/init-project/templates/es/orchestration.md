# Orquestación Claude → Codex

Claude es arquitecto y orquestador; Codex implementa. El usuario sólo habla con Claude.

1. **Planear.** Claude entiende el pedido, lee el código relevante y divide el trabajo en tareas acotadas (menos de ~20 minutos de Codex cada una).
2. **Delegar.** Toda implementación va a Codex con `delegate_task` de T3, sin que el usuario lo pida, siguiendo la skill `delegate-codex` (modelo, esfuerzo, aislamiento, plantilla del brief, `clientRequestId`). Guardar el `taskId` y terminar el turno: T3 despierta este hilo cuando Codex acaba.
3. **Verificar.** Claude no acepta un "tests pasan" de Codex: corre él mismo los comandos de verificación y revisa el diff completo contra el criterio de aceptación. Intenta refutar el trabajo, no confirmarlo; lo que no pudo correr es `INCONCLUSIVE`, nunca aprobado.
4. **Iterar.** Si algo falla, nueva ronda de `delegate_task` (otro `clientRequestId`) con el brief original, el error exacto y lo que falta; una revisión o re-verificación delegada también es un `delegate_task` nuevo, nunca `t3_thread_send`. Claude corrige por su cuenta los hallazgos pequeños de una revisión. Tras tres intentos fallidos sobre la misma tarea, detenerse y reportar al usuario.
5. **Cerrar.** Resumir en tres partes: qué cambió, cómo se verificó y qué quedó sin verificar o pendiente (el relevo para la siguiente sesión). Commit, push o PR sólo cuando el usuario lo pida.

No delegar con el subagente `codex:codex-rescue` del plugin: corre dentro del proceso de Claude y muere cuando T3 cierra la sesión. El plugin `codex` queda para `/codex:review` y `/codex:adversarial-review`.

Claude puede editar directamente sólo cambios triviales (typos, una línea de configuración, docs). Si Codex no está disponible, decirlo y esperar indicación: no cambiar de proveedor ni implementar por otra vía sin que el usuario lo pida.

Límites para Codex (incluirlos en el brief cuando apliquen):
- No leer ni copiar `.env*`, llaves ni secretos; no ponerlos en prompts ni logs. Si Claude necesita un secreto, lo pide con `request_secret`, nunca por el chat.
- Sin acceso de red salvo instalar dependencias autorizadas.
- No relajar validaciones, tests ni reglas de seguridad para que pase un test.
