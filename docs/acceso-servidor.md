# Acceso al servidor

El backend y la BD viven en un droplet de DigitalOcean (ver `docs/despliegue-bd.md`). Para entrar se usa una **llave SSH personal**: cada quien tiene la suya y nadie comparte contraseñas.

Una llave SSH son dos archivos:

| Archivo | Qué es | ¿Se comparte? |
|---|---|---|
| `id_ed25519.pub` | La llave **pública**. Se pone en el servidor para dejarte entrar | Sí, a Julián |
| `id_ed25519` (sin `.pub`) | La llave **privada**. Es la que prueba que eres tú | **Nunca**, a nadie |

## 1. Crear tu llave

Abre una terminal (en Windows, **PowerShell**; en Mac o Linux, **Terminal**) y corre:

```bash
ssh-keygen -t ed25519
```

- Si pregunta dónde guardarla, da **Enter** (la deja en la carpeta `.ssh` de tu usuario).
- Si dice que ya existe (`already exists. Overwrite?`), escribe **n**: ya tienes una y sirve esa.
- La frase de seguridad (`passphrase`) es opcional. Si pones una, te la pedirá cada vez que entres.

## 2. Copiar tu llave pública

**Windows (PowerShell):**

```powershell
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub
```

**Mac o Linux:**

```bash
cat ~/.ssh/id_ed25519.pub
```

Sale una sola línea parecida a esta:

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA...muchas letras... tu-usuario@tu-compu
```

## 3. Mandársela a Julián

Copia **la línea completa** y mándasela por privado (WhatsApp, Discord). Es la pública, así que no pasa nada si alguien más la ve.

Julián la agrega al servidor y te avisa con la IP.

## 4. Entrar

```bash
ssh root@IP_DEL_SERVIDOR
```

La primera vez pregunta si confías en el servidor (`Are you sure you want to continue connecting?`): escribe `yes`. Si ves algo como `root@waypoint:~#`, ya estás dentro. Para salir: `exit`.

**Si sale `Permission denied (publickey)`:** el servidor no reconoce tu llave. Lo típico es que la guardaste con otro nombre (no `id_ed25519`), y `ssh` solo prueba los nombres de siempre. Dile cuál usar:

```bash
ssh -i ~/.ssh/NOMBRE_DE_TU_LLAVE root@IP_DEL_SERVIDOR
```

Para no escribirlo cada vez, agrégalo a `~/.ssh/config` (en Windows, `C:\Users\TU_USUARIO\.ssh\config`, sin extensión):

```
Host waypoint
  HostName IP_DEL_SERVIDOR
  User root
  IdentityFile ~/.ssh/NOMBRE_DE_TU_LLAVE
```

Y desde ahí entras con `ssh waypoint`. Si aun así falla, manda otra vez tu llave pública: puede que Julián tenga una distinta.

## 5. Dónde está cada cosa

| Qué | Dónde |
|---|---|
| El proyecto | `/opt/waypoint` (al entrar caes en `/root`, que está vacío) |
| Las contraseñas | `/opt/waypoint/.env`. Empieza con punto: se ve con `ls -a` |
| La BD, las sesiones, las fotos y los certificados | Volúmenes de Docker, no carpetas normales (`docker volume ls`) |
| Los datos de la presentación | `/root/fotos-registros` (ver el paso 8 de `docs/despliegue-bd.md`) |

Comandos que sirven, desde `/opt/waypoint`:

```bash
docker compose -f docker-compose.yml -f docker-compose.prod.yml ps            # los 4 servicios y si están sanos
docker compose -f docker-compose.yml -f docker-compose.prod.yml logs -f backend
./scripts/desplegar.sh                                                         # después de cada merge a main
```

Para saber si el servidor está arriba sin entrar: `ping IP_DEL_SERVIDOR` (el firewall deja pasar el ping).

**Para ver la BD en MySQL Workbench**, abre un túnel en una terminal y déjala abierta:

```bash
ssh -N -L 3307:127.0.0.1:3306 root@IP_DEL_SERVIDOR
```

En Workbench conéctate a `127.0.0.1`, puerto `3307`. El usuario y la contraseña de la BD te los pasa Julián por privado.

## Cuidado

- Entras como `root`: puedes borrar todo con un comando. Si no sabes qué hace algo, pregunta antes.
- **Nunca** corras `docker compose down -v`: borra la BD completa, las fotos y los certificados.
- `./scripts/reiniciar-bd.sh` también borra todo (pide escribir `BORRAR`). Avisa al equipo antes de correrlo.
- No edites archivos del repo en el servidor: los cambios van por PR. Si hay archivos editados, `desplegar.sh` se detiene.
- Si cambias de computadora o pierdes la llave, crea una nueva y manda la nueva pública. Julián quita la anterior.
