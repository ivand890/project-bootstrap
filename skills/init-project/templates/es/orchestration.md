# Orquestación en T3

Solo para el hilo principal. El modelo activo planea, delega y verifica. Los hijos siguen su encargo y los límites de `AGENTS.md` sin volver a delegar.

1. **Planear.** Busca la issue por número, con `gh issue list` o en el hito. Usa sus criterios de aceptación como contrato. Lee el código y separa tareas que puedan verificarse de manera independiente.
2. **Delegar.** Usa el protocolo de la skill `delegate` incluido abajo. Para trabajo paralelo usa worktrees con archivos separados. Respeta la decisión del usuario sobre quién implementa y las instrucciones de T3.
3. **Verificar.** Lee el diff completo. Ejecuta personalmente cada comando de verificación una vez desde un estado limpio. Repite solo para concurrencia o tiempos. Marca como `INCONCLUSIVE` lo que no pudiste ejecutar.
4. **Iterar.** Incluye el error exacto y los criterios pendientes en cada nuevo encargo. Tras dos intentos fallidos, resuelve el rol `fallback` si está autorizado. Detente al tercer fallo.
5. **Revisar.** Atiende revisiones y comprobaciones de un PR antes de seguir con trabajo que dependa de él. Verifica cada hallazgo.
6. **Cerrar.** Indica qué criterios se cumplieron, cuáles fallaron y cuáles quedaron sin verificar. Resume los cambios, las pruebas y los pendientes. Los commits locales van en una rama de trabajo. Push y PR requieren autorización.

Puedes editar directamente documentación y cambios de hasta 10 líneas sin lógica nueva ni cambios de flujo. Para un arreglo acotado cuyo contexto ya conoces puedes superar ese límite y explicarlo en el resumen. Resuelve los conflictos al integrar worktrees y crea tú los scripts desechables fuera del repositorio. Verifica después de editar. Pide secretos únicamente con `request_secret`. Incluye en cada encargo los límites aplicables de `AGENTS.md`.
