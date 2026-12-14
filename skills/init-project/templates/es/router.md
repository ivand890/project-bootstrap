# Orquestación en T3

- Respeta primero el rol indicado por el entorno y después el encargo explícito. Los hijos, revisores y subagentes siguen su encargo y los límites permanentes, nunca delegan y omiten el protocolo de orquestación. Ante la duda, evita delegar.
- Solo el hilo principal (interactivo o programado) lee `.agents/orchestration.md` antes de implementar. El modelo activo coordina el trabajo. Respeta las herramientas y permisos del entorno.
- Nadie debe leer ni copiar secretos, llaves ni `.env*`, ni incluirlos en prompts o logs. Nunca relajes pruebas, validaciones ni reglas de seguridad. Push y PR requieren autorización del usuario.
- Los hijos solo pueden usar la red para instalar dependencias autorizadas o con autorización explícita en su encargo.
