# Backend independiente: preparación de migración

Esta rama prepara una instalación de Next.js y PostgreSQL independiente de
Supabase. La instalación actual continúa usando Supabase mientras no se active
el modo independiente. No aplicar estos archivos SQL a la base de Supabase.

## Estado

La migración aún requiere verificar todos los perfiles y áreas, la restauración
completa de una copia con datos reales y el funcionamiento detrás de HTTPS.
No utilizarla para el cambio definitivo hasta completar esas verificaciones.
Una copia tomada mientras se siga usando la aplicación no incluirá los cambios
posteriores: antes del corte se necesita una nueva copia y una ventana acordada.

## Preparación de la base

1. Preparar PostgreSQL 17 en un destino independiente y vacío. Comprobar su
   identidad y mantenerlo aislado de la red pública.
2. Con una cuenta administradora del destino, ejecutar `sql/000_preparar.sql`
   y después `sql/000_esquema_portable.sql`. El esquema portable es una
   instantánea: hay que comprobar que coincide con el origen actualizado.
3. Importar las tablas y las identidades de Supabase con `importar.cjs`, usando
   `COMITE_ORIGEN_URL`, `COMITE_DESTINO_ADMIN_URL` y
   `COMITE_DESTINO_INDEPENDIENTE=SI` en un entorno seguro. El origen debe ser de
   solo lectura; el importador exige un destino vacío y valida su estructura.
4. Ejecutar, en orden, `sql/001_autenticacion.sql`,
   `sql/002_permisos_sesion.sql`, `sql/003_importar_identidades.sql`,
   `sql/004_cuentas.sql`, `sql/005_rol_backend.sql` y
   `sql/006_disparador_usuarios.sql` en el destino independiente.
5. Configurar el rol de la aplicación con `preparar-rol.cjs` usando las
   variables `COMITE_DESTINO_ADMIN_URL`, `COMITE_BASE_ESPERADA`,
   `COMITE_BACKEND_PASSWORD` y `COMITE_DESTINO_INDEPENDIENTE=SI`.
   La contraseña se recibe del entorno y debe tener al menos 32 caracteres.

Los usuarios con hash bcrypt compatible pueden conservar su contraseña. Los
usuarios sin contraseña importable necesitan una contraseña temporal asignada
por administración. La copia contiene datos privados y hashes de contraseñas:
no subirla a GitHub ni incluirla en la imagen de la aplicación.

## Aplicación

`compose.yaml` prepara PostgreSQL 17 y Next.js; el puerto web queda ligado a
localhost. La imagen se construye con el modo independiente. Configurar
`COMITE_APP_URL` con la URL HTTPS real, `COMITE_DATABASE_URL` con el rol
limitado, `COMITE_AUTH_SECRET` con un secreto aleatorio de al menos 32
caracteres y `COMITE_POSTGRES_PASSWORD` mediante un mecanismo seguro de entorno.
El proxy HTTPS debe terminar TLS y reenviar al puerto local del servicio web.
La contraseña del administrador de PostgreSQL no es la del rol de la aplicación.

Para pruebas en una red local sin HTTPS se puede habilitar explícitamente
`COMITE_PERMITIR_HTTP_INSEGURO=si`, configurar `COMITE_APP_URL` con la URL HTTP
exacta de acceso y `COMITE_BIND_IP` con la IP local del servidor. HTTP envía las
contraseñas y los datos sin cifrar. Para uso permanente se recomienda HTTPS.

Para un respaldo importable en DBeaver, generar un archivo PostgreSQL de formato
personalizado desde la base independiente ya preparada y probar su restauración
en una base vacía. Los roles PostgreSQL son globales al servidor y deben estar
preparados en el destino; validar permisos y propietario tras restaurar. Un
volcado anterior del esquema `public` por sí solo no incluye las identidades de
autenticación necesarias para conservar contraseñas.

No se configura ningún respaldo automático. No eliminar volúmenes ni ejecutar
un corte hasta que exista una copia manual actualizada y verificada.
