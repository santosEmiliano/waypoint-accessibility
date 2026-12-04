# Correo

Cómo manda Waypoint el código para verificar el correo al registrarse (issue #140). Las rutas están en `docs/api.md` y cómo se guarda el registro pendiente, en `docs/autenticacion.md`.

- **Se manda con [Resend](https://resend.com)** por su API HTTPS, desde `no-responder@waypoint.lifestyle`.
- **No se usa SMTP** (Gmail, Nodemailer): DigitalOcean bloquea los puertos de correo (25, 465 y 587) en los droplets.
- **En local no hace falta cuenta:** sin `RESEND_API_KEY`, el código sale en la consola del backend.

```
 App ──► POST /auth/registro ──► backend ──HTTPS──► API de Resend ──► bandeja de la persona
                                    │
                                    └─► sin RESEND_API_KEY (desarrollo): el código sale en la consola
```

## Archivos

| Archivo | Para qué |
|---|---|
| `backend/src/correo.ts` | Arma el correo (texto y HTML) y lo manda a Resend, con un límite de 10 s |
| `backend/recursos/logo-correo.svg` | El logo de Waypoint en SVG. Es la fuente del PNG |
| `backend/recursos/logo-correo.png` | El logo que va **adjunto dentro del correo** (`cid:`). Gmail no muestra SVG, y una imagen enlazada a una URL no se ve en Outlook, que bloquea las imágenes externas |

El diseño sigue la pantalla de inicio de la app: el bloque oscuro con el logo, el código grande con la franja amarilla de la guía y una ruta de 3 puntos que dice en qué paso va la persona. Va en tablas con estilos en línea, porque los lectores de correo no aceptan CSS externo ni flexbox.

## Probar en local

No hace falta configurar nada. Con `RESEND_API_KEY` vacía en el `.env`, al registrarse la consola del backend muestra:

```
[correo] Sin RESEND_API_KEY, no se manda. Código para ana@ejemplo.com: 042817
```

Ese código se usa en `POST /auth/verificar`. Así se prueba sin gastar los correos del día.

## Resend

| | |
|---|---|
| Dominio | `waypoint.lifestyle`, verificado el 3 de diciembre de 2026 |
| Región | `us-east-1` (North Virginia) |
| Enable Sending | Prendido |
| Enable receiving | **Apagado**. Waypoint no recibe correos, y prenderlo pediría un MX en `@` que chocaría con el actual |
| Plan | Gratis: **100 correos al día y 3,000 al mes**. El límite diario se reinicia a medianoche UTC (6 p. m. en México) |

**Al pasarse del límite no se cobra nada:** Resend rechaza el envío y el registro responde `503 CORREO_NO_ENVIADO`. Cada registro y cada reenvío gastan un correo, y a un mismo correo se le mandan como máximo 5 por hora.

## Registros DNS en Hostinger

Los que pide Resend, en subdominios propios para no tocar los de la web y la API:

| Tipo | Nombre | Contenido | Para qué |
|---|---|---|---|
| TXT | `resend._domainkey` | La llave `p=MIGfMA...` que da Resend | **DKIM**: firma los correos con el dominio. Es lo que demuestra que vienen de Waypoint |
| CNAME | `send` | `send.forge.rmta.net` | El SPF y los rebotes del subdominio que usa Resend para enviar |
| CNAME | `rsend` | `rsend.forge.rmta.net` | Igual, para Resend |

Los que ya estaban y **se quedan como están**:

| Tipo | Nombre | Contenido | Para qué |
|---|---|---|---|
| TXT | `@` | `v=spf1 -all` | Nadie manda correos directo desde `@waypoint.lifestyle`. Resend manda desde `send`, que tiene su propio SPF |
| MX | `@` | `0 .` (MX nulo) | El dominio no recibe correos |
| TXT | `_dmarc` | `v=DMARC1; p=reject` | Los correos que dicen venir del dominio y no pasan SPF ni DKIM se rechazan. Los de Resend lo pasan porque van firmados con DKIM |

Resend sugiere un DMARC con `p=none`. Se dejó `p=reject` a propósito, porque es más estricto: rechaza los correos falsos con el dominio. Si un día los correos de Resend no pasaran DMARC, se bajaría a `p=none` mientras se revisa.

**Ojo con la tabla de Hostinger:** no muestra todos los registros a la vez (con 9 registros se ven 8). Para revisar qué está publicado, usar el DNS público y no la tabla:

```bash
nslookup -type=TXT resend._domainkey.waypoint.lifestyle 8.8.8.8
```

Y no agregar un segundo SPF en `@`: dos registros `v=spf1` en el mismo nombre hacen fallar el SPF.

## Firewall

**No se abrió nada.** El backend llama a la API de Resend por HTTPS (salida por el 443), que ya estaba permitida. Se comprobó desde el servidor:

```bash
curl -s -o /dev/null -w "%{http_code}\n" https://api.resend.com
```

Cualquier código (`200`, `401`, `404`) significa que hay salida. Si da `000`, algo la bloquea.

## La llave de Resend (`RESEND_API_KEY`)

- Se crea en Resend, en **API Keys → Create**, con permiso **Sending access** y solo para `waypoint.lifestyle`. Resend la muestra **una sola vez**.
- Va **solo** en el `.env` del servidor. **Nunca** en el repo, en un PR, en Postman ni en el chat del equipo.
- En el servidor es obligatoria: sin ella, el registro responde `503 CORREO_NO_ENVIADO`, porque nadie podría recibir su código.
- Si se filtra, se borra en Resend, se crea otra y se cambia en el `.env` del servidor.

Después de ponerla o cambiarla, en el servidor:

```bash
cd /opt/waypoint
./scripts/desplegar.sh
```

El script detecta que cambió la configuración y recrea el backend.

## Comprobar que los correos llegan bien

1. Registrarse con un correo real de Gmail (desde la app o Postman).
2. En el correo: los tres puntos → **Mostrar original**.
3. Debe decir **SPF: PASS**, **DKIM: PASS** y **DMARC: PASS**.

Si el correo no llega, los motivos salen en la consola del backend (`docker compose -f docker-compose.yml -f docker-compose.prod.yml logs backend`) y en Resend, en **Logs**.

## Cómo llega a cada servicio

Prueba del 3 de diciembre de 2026, con el backend en el servidor. En Resend todos los correos salieron como **Delivered**: el servidor de cada destino los aceptó. Lo que cambia es dónde los deja después.

| Destino | Dónde quedó el correo |
|---|---|
| Gmail | Bandeja de entrada |
| `outlook.com` | Correo no deseado |
| Correo institucional de la UAA (`edu.uaa.mx`, Microsoft 365) | No aparece: ni en la bandeja, ni en no deseado, ni en la cuarentena que puede ver el usuario |

Lo más probable es que Microsoft desconfíe de un dominio recién creado y que la UAA, con reglas más estrictas que `outlook.com`, lo retenga en una cuarentena que solo ve su área de TI. No se pudo confirmar: el rastreo del mensaje en Microsoft 365 solo lo puede hacer un administrador de la UAA.

Ese mismo día se encontró que el registro `_dmarc` de la tabla de arriba **no estaba publicado** en el DNS, y se agregó en Hostinger (TTL 3600). Las pruebas de Outlook y de la UAA fueron antes de agregarlo y no se repitieron después.

Qué se puede hacer:

- **UAA:** pedirle a TI que permita el dominio `waypoint.lifestyle`. Para que lo busquen, en Resend se abre el correo y se copia el identificador del mensaje.
- **Outlook:** marcar el correo como "No es correo no deseado". Con el tiempo Microsoft aprende que el remitente es legítimo.
- **Mientras tanto,** para probar o presentar se usa un correo de Gmail.
