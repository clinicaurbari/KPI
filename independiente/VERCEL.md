# Vercel con PostgreSQL independiente

Esta preparación permite usar el mismo backend de Next.js en Vercel y en Ubuntu.
Supabase puede alojar PostgreSQL, pero la aplicación independiente gestiona sus
propias sesiones y cuentas. El modo original de Supabase sigue disponible hasta
que se cambie expresamente la configuración del despliegue.

## Destino y aislamiento

Preparar primero una base PostgreSQL independiente para pruebas. No ejecutar
los scripts de `sql/000_preparar.sql` a `sql/006_disparador_usuarios.sql` sobre
la base integrada que utiliza actualmente Supabase Auth: crean o modifican
objetos que la instalación existente también utiliza. Una base adicional en
el mismo servidor PostgreSQL es una posibilidad, siempre que su conectividad,
permisos y capacidad se hayan comprobado antes. Los roles de PostgreSQL son
globales al servidor; no cambiar roles existentes sin revisar su uso.

La copia del comité para Ubuntu contiene el esquema de autenticación y los
datos existentes, pero es una instantánea y no incluye los cambios posteriores.
Para el corte se necesita una nueva copia consistente, verificada y actualizada.
No enviar copias, contraseñas, hashes ni conexiones al repositorio o a logs.

## Variables del despliegue

Configurar los siguientes valores como variables de entorno protegidas en el
proyecto Vercel, primero para una vista previa aislada:

- `COMITE_BACKEND`: `independiente`.
- `NEXT_PUBLIC_COMITE_BACKEND`: `independiente`. Se incorpora al compilar.
- `COMITE_APP_URL`: la URL HTTPS exacta del entorno que se va a probar.
- `COMITE_DATABASE_URL`: conexión PostgreSQL con TLS y un rol limitado
  `comite_backend`; nunca debe tener el prefijo `NEXT_PUBLIC_`.
- `COMITE_DATABASE_CA`: certificado raíz oficial del proveedor en formato PEM.
  Si la URL contiene `sslmode`, usar `verify-full`; no combinar con rutas de
  certificados en la URL. El backend verifica el certificado y el nombre del
  servidor y rechaza conexiones que no pasen esa verificación.
- `COMITE_AUTH_SECRET`: secreto aleatorio de al menos 32 caracteres.

La URL y el secreto de la vista previa deben ser exclusivos de ese entorno. No
apuntar pruebas de escritura a los datos activos. Comprobar que la conexión
emplea verificación de certificado y que el proveedor permite conectar con el
rol limitado. Si se utiliza un pooler transaccional, validar las transacciones,
`SET LOCAL ROLE` y las identidades con peticiones concurrentes; no depender de
estado de sesión que deba sobrevivir fuera de una transacción.

Cada función de Vercel puede abrir su propio pool. El servidor limita ese pool
en Vercel y libera conexiones inactivas; aun así es necesario verificar el
límite total de conexiones con la concurrencia real y el plan de PostgreSQL.

## Antes de cambiar el enlace público

Verificar en la vista previa: ingreso y cierre de sesión; expiración, suspensión
y revocación; cambio y restablecimiento de contraseña; altas de usuario; roles y
aislamiento por área; objetivos, avances, tareas, actas y auditoría. Verificar
también reinicios y que la versión actual continúe funcionando. Los resultados
de las pruebas locales no sustituyen un ensayo de extremo a extremo en Vercel
con la base y el pooler elegidos.

La aplicación de Ubuntu y la de Vercel no sincronizan sus bases por compartir
código. Si se desea cambiar de una base a otra, elegir una fuente de datos,
acordar una ventana sin escrituras y copiar y verificar los últimos cambios.
Antes de cualquier reversión, conservar y conciliar las escrituras posteriores
al cambio; volver a una versión anterior por sí solo no recupera esos datos.
