"""Prueba destructiva únicamente sobre una base ficticia dedicada ya migrada.

Uso: python supabase/tests/concurrencia_admin.py <contenedor> <base>
No elimina bases ni recursos. La base queda modificada para inspección.
"""
import subprocess
import sys
import time

container, database = sys.argv[1:3]
base = ['docker', 'exec', '-i', container, 'psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', database]

def run(sql):
    return subprocess.run(base, input=sql, text=True, capture_output=True, check=True)

run("""
insert into auth.users(id,email) values ('00000000-0000-0000-0000-000000000005','admin2@test.local');
update public.usuarios set activo=true, perfil_id=(select id from public.perfiles_acceso where nombre='Administrador') where id='00000000-0000-0000-0000-000000000005';
""")
first = subprocess.Popen(base, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
first.stdin.write("begin; update public.usuarios set activo=false where id='00000000-0000-0000-0000-000000000001'; select pg_sleep(3); commit;\n")
first.stdin.close()
time.sleep(1)
second = subprocess.Popen(base, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
out2, err2 = second.communicate("begin; update public.usuarios set activo=false where id='00000000-0000-0000-0000-000000000005'; commit;\n", timeout=20)
first.wait(timeout=20)
err1 = first.stderr.read()
result = run('select count(*) from public.usuarios u join public.perfiles_acceso p on p.id=u.perfil_id where u.activo and p.activo and p.es_administrador;')
print('Primera transacción:', first.returncode, err1.strip())
print('Segunda transacción:', second.returncode, err2.strip())
print('Administradores restantes:', result.stdout.strip())
if first.returncode != 0 or second.returncode == 0 or ' 1' not in result.stdout:
    raise SystemExit('FALLO: la protección concurrente no conservó un administrador')
