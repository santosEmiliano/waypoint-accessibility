# Reporte técnico: interfaces, estado, recursos móviles, persistencia local y comunicación

Esta es mi parte del reporte técnico (issue #70), las secciones 12 a 16 del PDF. Aquí explico qué decidí en el front y por qué, y qué cosas probé y descarté en el camino. El código está en `frontend/lib/` y los resultados de las pruebas en `docs/pruebas/`.

La app es un solo proyecto de Flutter que se compila para iPhone, web y macOS. Solo donde el repo de clase no tenía ejemplo, como las peticiones HTTP o los sensores, elegí el paquete más directo que encontré.

## 1. Diseño de interfaces

### 1.1 Cómo lo diseñé

Antes de escribir código dibujé las pantallas principales como mockups, en modo claro y oscuro, para iPhone (390 × 844) y para web y escritorio (1280 de ancho). Así pude corregir el diseño varias veces sin rehacer pantallas en Flutter.

La primera versión la rechacé completa, menos el dock, Inicio y el detalle. Tenía tarjetas con una etiqueta de estado en la esquina, una tabla con cápsulas de colores y un tema morado, y se veía como cualquier app de reportes. Para la segunda me fui por el tema del proyecto, que es la accesibilidad física del campus, y tomé de los letreros:

- El logo es una cuadrícula de 3 × 3 puntos. La misma cuadrícula sale de textura en la pantalla de entrada.
- Cada reporte pasa por cuatro paradas (Reportado, En análisis, En atención y Resuelto) y un punto amarillo marca en cuál va. Con eso quité las etiquetas de estado, y el estado se entiende por la posición y el texto, no nada más por el color.
- El amarillo casi no aparece y siempre quiere decir "aquí está". Los botones principales son negros en claro y blancos en oscuro.
- La letra es Atkinson Hyperlegible Next, del Braille Institute, que está hecha para personas con baja visión. Va dentro de la app y no se descarga de internet, para que también funcione sin conexión.

Los colores tienen nombre (`suelo`, `placa`, `tinta`, `guia`, `aviso`…) y cada uno trae su valor para claro y para oscuro. En Flutter viven en una `ThemeExtension` (`ColoresWaypoint`) y las pantallas los piden con `context.colores`, así que cambiar de tema no me obligó a tocar ninguna pantalla.

### 1.2 Pantallas

| Pantalla del PDF | En Waypoint |
|---|---|
| Inicio de sesión | Acceso, con tres vistas en la misma pantalla: entrar, crear cuenta y escribir el código que llega al correo |
| Principal | Inicio, con el saludo, cuántos reportes hay en cada parada, el botón "Reportar una barrera" y los tres últimos cambios |
| Listado | Reportes, agrupados por parada, con búsqueda y filtros de parada y categoría. Carga de 10 en 10 para paginar las peticiones |
| Detalle | Detalle, con las fotos, los datos, la ubicación y el recorrido con fechas, quién movió el reporte y sus notas |
| Formulario crear/editar | Nuevo reporte, en dos pasos ("Qué pasa" y "Dónde y fotos") |
| Administración y seguimiento | La Bandeja del operador ("Asignados a ti" y "Por tomar") y el panel del operador dentro del detalle |
| Perfil/configuración | Perfil, con los datos de la cuenta, el tema, el tamaño del texto y cerrar sesión |

Aparte está el visor de fotos a pantalla completa, con zoom.

Al principio el registro y la entrada eran dos pantallas separadas, pero la cabecera con el logo se volvía a dibujar en cada cambio y se sentía raro. Las junté en una sola y un `AnimatedSwitcher` cambia nada más el formulario, la cabecera se queda en su lugar.

El formulario de un reporte lo partí en dos pasos para que en el teléfono cada uno quepa sin tener que bajar, y para que la cámara y el GPS queden juntos en el paso del lugar. Las categorías no están escritas en la app, salen de la base de datos con `GET /categorias`, porque un reporte no se puede guardar sin una.

Cuando a algo le falta un requisito lo marco con borde punteado y digo qué falta. El caso más importante es "Marcar como resuelto". El botón aparece bloqueado con un candado y una lista dice que falta la foto de atención, que es la regla obligatoria del sistema. Preferí eso a un botón gris sin explicación. El backend revisa la regla otra vez de todos modos.

### 1.3 Navegación

Para navegar uso `Navigator.push` con `MaterialPageRoute`, como en los ejemplos de clase. No usé rutas con nombre ni `go_router` porque el repo del profe no los usa y eran piezas de más para explicar en la defensa.

Las secciones principales (Inicio, Reportes y Bandeja) están en un `IndexedStack`, que también viene de clase, y cada sección tiene su propio `Navigator`. Gracias a eso el detalle de un reporte se abre dentro de la pestaña y el dock sigue visible, como en el mockup. Si se toca la pestaña en la que ya estás, regresa a su pantalla principal. Pensé en dibujar otro dock dentro del detalle, pero iban a quedar dos docks que había que mantener iguales a mano.

Los botones del dock cambian según el rol que manda la API. El usuario normal ve Inicio, Reportes, Nuevo y Perfil, y el operador ve Bandeja en lugar de Nuevo (`rutas/destinos.dart`). Esconder botones no es seguridad, los permisos los revisa el backend en cada ruta. En la app solo sirve para no enseñar lo que esa persona no puede usar.

### 1.4 Diseño responsivo

A partir de 840 px de ancho el dock de abajo se cambia por un encabezado arriba (`EncabezadoWeb`), como en las apps de escritorio. Con menos de 840 px se usa el dock aunque sea la web abierta en un teléfono. Lo decido con `LayoutBuilder` y el ancho que hay, no con la plataforma, y por eso la ventana de macOS se acomoda sola cuando le cambias el tamaño.

El contenido tiene un ancho máximo y va centrado. Los formularios del acceso llegan a 480 px y el listado, el detalle y el formulario de reporte andan entre 560 y 640. Así en un monitor grande el texto no se estira de lado a lado. Las hojas de filtros ocupan como mucho el 80 % del alto de la pantalla.

### 1.5 Accesibilidad

Todos los botones que solo tienen ícono llevan una etiqueta para el lector de pantalla, y las seis casillas del código del correo se leen como un solo campo. Los botones miden por lo menos 44 px (los principales, 56) y el texto tiene un contraste de 4.5 a 1 en los dos temas. El texto crece con el tamaño que tenga el teléfono, y en el perfil agregué dos tamaños más, uno 15 % más grande y otro 30 % más grande. Las animaciones se detienen con la función de "Reducir movimiento" del celular, lo explico en la parte de animaciones.

### 1.6 Formularios y validación

Los formularios siguen el patrón que vimos en clase: un `GlobalKey<FormState>`, un `TextEditingController` por campo con su `dispose`, `TextFormField` con `validator`, una variable para no mandar dos veces mientras se espera la respuesta, y `try/catch/finally` revisando `mounted`.

Hice un solo componente de campo (`CampoWaypoint`, con la etiqueta arriba, el error abajo y "Mostrar" en las contraseñas) y lo uso en todos los formularios. Las validaciones son funciones sueltas en `utilidades/validadores.dart` con las mismas reglas que el servidor. Si aun así el servidor rechaza un campo, el error aparece debajo de ese campo con `forceErrorText`, y si no es de un campo sale como aviso abajo. Cerrar el formulario con algo escrito pide confirmación antes.

## 2. Manejo de estado

### 2.1 `setState` y la sesión pasada por constructor

En clase el estado se maneja con `setState` y los servicios se reciben por el constructor, como `GestorIncidencias({AlmacenLocal? almacen})`. Hice lo mismo. Cada pantalla guarda su propio estado con `setState` (si está cargando, el error, la lista, el filtro que se eligió) y lo que comparten todas las pantallas vive en una clase, `Sesion` (`servicios/sesion.dart`). Esa clase se crea una vez al abrir la app y se pasa por constructor a las pantallas que la necesitan.

Al inicio planeé usar Provider solo para la sesión. Lo quité cuando revisé el repo de clase y vi que no lo usa. Pasar la sesión por constructor hace lo mismo con menos trabajo. Riverpod o Bloc ni los consideré, la app no comparte tanto estado como para necesitarlos.

### 2.2 Qué guarda `Sesion`

| Pieza | Qué es | Quién la usa |
|---|---|---|
| `usuario` | La cuenta que tiene la sesión abierta, con su rol | El armazón para elegir el dock, y el perfil |
| `repositorio` | Por donde se piden todos los datos (2.3) | Todas las pantallas |
| `cambiosReportes` | Un `ValueNotifier<int>` que sube cada vez que algo cambió | Inicio, Reportes, Bandeja y Detalle, que vuelven a pedir sus datos |
| `sinConexion` | Un `ValueNotifier<bool>` | El armazón, que pone o quita el aviso de sin conexión |
| `sesionVencida` | Un `ValueNotifier<int>` | El armazón, que regresa al login con el mensaje "Tu sesión terminó" |
| `preferencias` | El tema y el tamaño del texto | La raíz de la app y el perfil |

Con los `ValueNotifier` una pantalla no tiene que conocer a las otras. Por ejemplo, cuando el operador mueve un reporte desde el detalle, el panel solo llama a `avisarCambio()` y el detalle, la bandeja, el listado e Inicio se recargan solos. El botón Actualizar, agitar el teléfono y que regrese la conexión usan ese mismo aviso.

### 2.3 Un repositorio con tres versiones

Ninguna pantalla usa `http` directo, todas hablan con una interfaz, `RepositorioWaypoint`, que tiene tres versiones:

| Versión | Para qué |
|---|---|
| `RepositorioFalso` | Datos en memoria. Con este hice el front mientras la API no existía, y se usa con `--dart-define=DATOS_FALSOS=true` |
| `RepositorioApi` | La API real con el paquete `http`, con el token en `Authorization: Bearer`, un límite de 15 s por petición y `multipart` para las fotos |
| `RepositorioConCache` | Envuelve al de la API y guarda lo que se consulta (sección 4) |

Por esta interfaz pude avanzar con las pantallas mientras Harim hacía la API, y cuando cambié a la API real no tuve que tocar ninguna pantalla. Las pruebas automáticas usan una cuarta versión (`test/ayudas/repositorio_prueba.dart`) que cuenta las peticiones y puede simular fallas.

Todos los errores llegan como `ErrorApi`, con el `codigo` y el `mensaje` que manda el backend, y los errores por campo si los hay. A la pantalla no le importa si falló la red, el servidor o una validación, muestra el mensaje y según el código decide qué hacer.

### 2.4 Cuando dos personas mueven el mismo reporte

Si dos operadores toman el mismo reporte, el backend se lo da al primero y al segundo le responde `REPORTE_YA_ASIGNADO`. Si alguien intenta mover un reporte que otro ya movió, le responde `ESTADO_DESACTUALIZADO`. En los dos casos el panel del operador muestra el mensaje y vuelve a cargar el reporte, para que nadie se quede viendo un estado viejo.

## 3. Integración de recursos móviles

Todos los recursos del teléfono están en un servicio, `servicios/dispositivo.dart`, que también se recibe por constructor. En las pruebas automáticas lo cambio por `DispositivoFalso`, porque ahí no hay cámara ni GPS.

| Recurso | Paquete | Dónde se usa |
|---|---|---|
| Cámara | `image_picker` | Las fotos del reporte y la foto de atención del operador |
| Galería | `image_picker` | Las mismas fotos, eligiendo varias a la vez |
| Geolocalización | `geolocator` | El paso 2 del formulario |
| Permisos | Textos en `Info.plist` | Cámara, fotos y ubicación |
| Acelerómetro | `sensors_plus` | Agitar para actualizar |
| Gestos | Widgets de Flutter | Jalar para recargar, deslizar fotos y hacer zoom |
| Animaciones | `AnimationController` y `AnimatedSwitcher` | El logo, el acceso, el listado y los cambios de pantalla |

### 3.1 Cámara y galería

Antes de subir una foto la achico a 1600 px de ancho y la guardo como JPEG con calidad 80. Una foto del iPhone pesa varios MB y a ese tamaño se ve igual de bien en el detalle, además de que JPEG es el formato que acepta la API. Se pueden poner hasta 5 fotos por reporte. Al llegar a 5 se desactivan los botones de cámara y galería, y la galería solo deja elegir las que faltan. En escritorio no hay cámara, ahí solo se eligen archivos.

### 3.2 Geolocalización

Cuando se toca "Usar mi ubicación", la app revisa si la ubicación del teléfono está prendida, pide el permiso si hace falta y toma la posición con alta precisión, esperando máximo 20 s. Las coordenadas son opcionales y la referencia escrita es obligatoria, igual que en la base de datos, porque dentro de un edificio el GPS falla seguido y la persona también puede negar el permiso. En esos casos el reporte se manda solo con la referencia, por ejemplo "Edificio 1, planta baja, junto a la escalera".

### 3.3 Permisos

Cada permiso lleva en `Info.plist` un texto que explica para qué lo uso. Si falta ese texto iOS cierra la app en cuanto se pide el permiso. Si la persona dice que no, la app sigue abierta, explica qué pasó y ofrece un botón para abrir los ajustes de Waypoint. Con la ubicación separé dos casos, que el teléfono tenga la ubicación apagada o que solo Waypoint no tenga permiso, porque se arreglan en lugares distintos.

### 3.4 Acelerómetro

Agitar el teléfono actualiza Inicio, Reportes, la Bandeja y el detalle, con una vibración corta y el aviso "Actualizando…".

Leo la aceleración sin la gravedad (`userAccelerometerEventStream`) y cuento una sacudida cuando hay tres golpes de más de 12 m/s² en menos de 900 ms. Después de una sacudida ignoro todo durante 2 s para no actualizar dos veces (`servicios/detector_sacudida.dart`). La primera versión actualizaba con un solo golpe fuerte y pasaba con un tropiezo o con dejar el teléfono en la mesa. Con el formulario abierto no hace nada, para no perder lo que se está escribiendo.

El PDF deja usar otra opción en web y escritorio. Como ahí no hay acelerómetro, el encabezado trae un botón Actualizar que hace lo mismo.

### 3.5 Gestos

Se puede jalar hacia abajo para recargar en Inicio, Reportes, la Bandeja y el detalle. Las fotos del detalle se deslizan con el dedo y tienen un contador («1 de 3»). En el visor se hace zoom con dos dedos o con doble toque, y en escritorio las flechas cambian de foto y Esc cierra el visor.

### 3.6 Animaciones

El logo "respira" en la entrada y mientras algo carga, es una animación en la que, el círculo amarillo del logo crece y se achica en un porcentaje cada poco tiempo. El cambio entre entrar, crear cuenta y escribir el código se desliza, y el punto amarillo suelta un anillo cada vez. En el listado la línea del recorrido se dibuja de arriba abajo y cada parada crece cuando aparece. Las pantallas entran deslizándose y las hojas suben desde abajo.

Todas se detienen con la opción de "Reducir movimiento" en los celulares, aunque eso ocasionó un error que salió en la prueba 9.4. En iOS ese ajuste le llega a Flutter por `AccessibilityFeatures.reduceMotion` y no por `disableAnimations`, que es el de Android, y yo solo revisaba el segundo. Ahora `aplicacion.dart` revisa los dos, también si se cambian con la app abierta, y deja el resultado en un solo lugar que consultan todas las pantallas. Con el ajuste prendido el logo se queda quieto, las pantallas aparecen con un desvanecido y las hojas ya no suben animadas.

## 4. Persistencia local

### 4.1 Qué se guarda en el teléfono

| Dato | Para qué | Cuándo se borra |
|---|---|---|
| La sesión (token y usuario) | Abrir la app sin volver a entrar, aunque no haya internet | Al cerrar sesión o si el token venció |
| La caché de lo consultado, una por cuenta | Enseñar lo último que se vio cuando no hay conexión | Al cerrar sesión |
| Las preferencias (tema y tamaño del texto) | Que la app abra ya con ellas | Nunca, porque son del teléfono y no de la cuenta |

### 4.2 Con qué se guarda

Uso `shared_preferences` (`SharedPreferencesAsync`) y guardo JSON, igual que `almacen_local.dart` del repo de clase. Funciona igual en iPhone, web, macOS y Windows. Todo pasa por una interfaz mía, `AlmacenLocal`, que tiene la versión real y otra en memoria para las pruebas.

Descarté `sqflite` porque no funciona en web. Drift sí funciona, pero mete más paquetes, generación de código y archivos aparte para la web, y yo solo necesitaba guardar respuestas de la API por su nombre, sin consultas entre tablas. Los datos de verdad están en la base del servidor y en el teléfono solo queda una copia de lo último que se consultó.

### 4.3 La caché envuelve al repositorio

`RepositorioConCache` tiene la misma interfaz que `RepositorioApi` y lo envuelve. Cada consulta que sale bien se guarda con una clave que incluye la cuenta, por ejemplo `cache:<id de usuario>:reportes:<filtros>`. Si una consulta falla porque no hay conexión, responde con lo guardado y prende `sinConexion`. Lo que nunca se consultó con internet sigue fallando y la pantalla lo muestra con un botón «Reintentar».

Como la caché tiene la misma interfaz, ninguna pantalla cambió para leer lo guardado. Primero pensé en guardar desde cada pantalla, pero iba a repetir el mismo código en todas. Tampoco hice una caché única para todo el teléfono, porque si otra persona entraba en el mismo teléfono iba a ver los reportes de la anterior.

Las categorías y los estados los pido y los guardo apenas se entra, sin esperar a que alguien abra el formulario (lo explico en la sección 7). Y si una respuesta llega después de cerrar sesión o de cambiar de cuenta, ya no se guarda.

### 4.4 Lo que no se guarda para después

Solo se guardan las consultas. Crear, editar, cancelar, subir fotos y mover un reporte necesitan al servidor. Sin conexión fallan con el mensaje "No se pudo conectar con el servidor" y el formulario se queda abierto con lo escrito, para mandarlo cuando regrese el internet. Una cola de acciones pendientes me habría obligado a resolver qué pasa si el operador movió el reporte que alguien editó sin conexión, en qué orden se mandan y cuántas veces se reintenta. El proyecto no lo pide y preferí no complicar las cosas.

### 4.5 Cómo se comporta sin conexión

La sesión se recupera en `main()`, antes de dibujar la primera pantalla, así que si había sesión la app abre directo en Inicio aunque no haya internet. Por detrás se confirma el token con el servidor y si ya venció regresa al login.

Mientras no hay conexión, arriba sale "Sin conexión. Ves lo último que se guardó." con un botón "Reintentar", y la app no se cierra en ningún caso. Cada 10 s pregunta al servidor con `GET /health`, y cuando contesta el aviso se quita solo y las pantallas vuelven a pedir sus datos.

Cerrar sesión funciona siempre, también sin internet, porque borra la sesión y la caché de esa cuenta en el teléfono aunque el servidor no conteste.

## 5. Comunicación entre dispositivos

### 5.1 Todo pasa por la API

Ningún cliente habla con otro ni con la base de datos. El iPhone, la web y la app de macOS usan la misma API REST (`https://api.waypoint.lifestyle`), y lo que vale es lo que está en la base de datos del servidor. Un reporte que se crea en el iPhone ya existe en cuanto la API responde, y cualquier otro dispositivo lo ve la siguiente vez que pide los datos.

La dirección de la API se pone al compilar con `--dart-define=API_URL=...` (`servicios/config_api.dart`). Con el mismo código corro la app con el backend de mi laptop o contra el de producción.

### 5.2 Cómo se entera un dispositivo de un cambio en otro

El PDF no pide tiempo real, así que no usé WebSockets ni notificaciones push. Un dispositivo vuelve a pedir los datos cuando se abre una pantalla o se regresa a ella, cuando se jala hacia abajo, cuando se agita el teléfono o se toca Actualizar en web y escritorio, cuando regresa la conexión, y cuando la misma persona hace algo (crear, editar, cancelar, tomar o mover un reporte).

Todo eso usa el mismo aviso, `cambiosReportes`, así que las pantallas abiertas se actualizan juntas. Por ejemplo, si Ana crea un reporte con foto en su iPhone. El operador lo ve en su Bandeja de la web al actualizar, lo toma y lo pasa a En análisis, y Ana ve el cambio en el recorrido de su reporte cuando agita el teléfono.

### 5.3 Choques entre dispositivos

Dos personas pueden querer hacer algo con el mismo reporte al mismo tiempo, y en ese caso decide el backend. Si dos operadores lo toman, gana el primero y al segundo le sale `REPORTE_YA_ASIGNADO` con el reporte ya recargado. Si un operador mueve un reporte que ya había cambiado, le sale `ESTADO_DESACTUALIZADO` y el panel se recarga. Y si el dueño intenta cancelar un reporte que el operador ya pasó a En análisis, el backend lo rechaza y la app enseña el mensaje en la hoja de cancelar.

### 5.4 Sesión y seguridad

Cada petición lleva el token en `Authorization: Bearer`. Si el servidor contesta `401 NO_AUTENTICADO`, la app cierra todo y regresa al acceso con el mensaje "Tu sesión terminó".

En producción todo va por HTTPS, y no había otra opción. Una web publicada en HTTPS no puede llamar a una API en HTTP, la cámara y la ubicación del navegador solo funcionan con HTTPS, e iOS y macOS bloquean `http://` hacia internet. La app solo deja usar HTTP dentro de la red local (`NSAllowsLocalNetworking`), que es lo que usé para probar con el backend en mi laptop.

La web (`waypoint.lifestyle`) y la API (`api.waypoint.lifestyle`) están en dominios distintos, así que la API tiene que permitir el origen de la web con CORS. Sin eso el navegador carga la página pero bloquea todas las respuestas.

### 5.5 Cómo lo probamos

Probamos el flujo completo con los dos roles en dos dispositivos contra el backend real, primero en la red local y luego en producción, con Harim como operador. Creé un reporte con fotos, Harim lo tomó, lo pasó por los cuatro estados, subió la foto de atención y lo resolvió, y cada cambio se veía en el otro dispositivo. También probé crear una cuenta con un correo real y su código. La prueba 9.1 del PDF la documenta Harim.

## 6. Pruebas de esta parte

Las pruebas automáticas del front corren con `flutter test` desde `frontend/` y `flutter analyze` no marca nada. Son 196 pruebas de widgets. Revisan lo que vería una persona (textos, navegación, mensajes y lo que lee el lector de pantalla) y no detalles internos del código.

| Qué se prueba | Archivos |
|---|---|
| Acceso, registro y código del correo | `inicio_sesion`, `registro`, `verificacion`, `campo_codigo`, `validadores` |
| Pantallas y navegación por rol | `principal`, `listado`, `detalle`, `formulario`, `administracion`, `perfil`, `navegacion` |
| Estado, sesión y persistencia | `sesion`, `persistencia`, `almacen_local`, `repositorio_api`, `repositorio_falso` |
| Recursos y accesibilidad | `acelerometro`, `movimiento`, `tema` |

Las pruebas 9.3 (conexión interrumpida) y 9.4 (recursos móviles) las hice en un iPhone físico con la app en modo `release`. Cada una encontró un error, lo corregí y repetí el paso. Todo el detalle está en `docs/pruebas/9.3-conexion-interrumpida.md` y `docs/pruebas/9.4-recursos-moviles.md`.

## 7. Problemas encontrados y soluciones

| Problema | Por qué pasaba | Cómo lo resolví |
|---|---|---|
| En el iPhone el teclado no se cerraba y tapaba el botón "Entrar" | Flutter no cierra el teclado al tocar fuera del campo | El campo pierde el foco al tocar fuera (`onTapOutside`) y en el acceso el teclado se cierra al arrastrar |
| Sin conexión, el formulario de "Nuevo" no abría (prueba 9.3) | Pedía las categorías al abrirse y la caché solo tenía lo que se había consultado con internet | Ahora pido las categorías y los estados al entrar. Al revisarlo encontré otro caso, si se cerraba la sesión mientras esa petición iba en camino, la respuesta volvía a guardar datos de una cuenta cerrada. Ahora esa respuesta se ignora |
| Con "Reducir movimiento" del iPhone las animaciones seguían (prueba 9.4) | En iOS el ajuste llega por `reduceMotion` y yo solo revisaba `disableAnimations`, que es el de Android | La raíz de la app revisa los dos y deja el resultado donde las pantallas ya lo buscaban. Hay cinco pruebas para esto |
| Un tropiezo o dejar el teléfono en la mesa actualizaba la pantalla | Bastaba un golpe fuerte | Ahora tienen que ser tres golpes en menos de 900 ms, con 2 s de pausa después |
| En la web, Actualizar no cambiaba el detalle mientras Harim movía el reporte | El detalle no escuchaba el aviso de cambios | El detalle escucha `cambiosReportes` como las demás pantallas, y quité sus recargas manuales para no pedir el reporte dos veces |
| Al llegar al listado desde una parada de Inicio, el filtro de categoría decía "Todas" y la parada solo se quitaba con la "x" | La parada y la categoría tenían hojas separadas que no sabían una de la otra | Una sola hoja "Filtrar reportes" con los dos grupos, lo activo ya marcado y un botón "Quitar todos" |
| El detalle tapaba el dock | El detalle se abría encima de todo el armazón | Un `Navigator` por pestaña, y el detalle se abre dentro de su sección |
| Sin internet había que volver a iniciar sesión | La sesión solo vivía en memoria | Se guarda en el teléfono y se recupera en `main()` antes de abrir la app |
| La web publicada no podía hablar con la API | Están en dos dominios y el navegador bloquea las respuestas sin CORS | La API permite el origen de la web (`CORS_ORIGIN`) y la web se compila con la dirección HTTPS de la API |
| Después de publicar, el navegador seguía mostrando la versión vieja de la web | Flutter web guarda la app en un service worker | Revisar en una ventana privada o recargar sin caché |

## 8. Lo que quedó pendiente o con límites

No hay tiempo real. Un cambio hecho en otro dispositivo se ve al actualizar, agitar, jalar hacia abajo o volver a la pantalla. El PDF no lo pide y preferí no meter WebSockets.

Las acciones sin conexión no se guardan para mandarlas después (sección 4.4).

El token se guarda con `shared_preferences`, que no lo cifra. En iOS queda dentro del espacio privado de la app, pero sería más seguro guardarlo en el Keychain. Lo dejé así porque el mismo código tenía que funcionar en la web.

Usamos iPhone en lugar de Android, con el permiso que dio el profe en clase. Con un Apple ID gratuito la app instalada deja de abrir a los 7 días y hay que volver a instalarla.

No compilé el ejecutable de Windows porque un `.exe` solo se puede compilar desde Windows. La versión de escritorio que entregamos es la de macOS.

## 9. Uso de inteligencia artificial

El PDF permite usar IA como apoyo (sección 8.8). En mi parte la usé en cosas específicas, por ejemplo:

- En el diseño de las interfaces, para armar los mockups de las pantallas en claro y oscuro y comparar varias versiones antes de pasarlas a Flutter. Qué se quedaba y qué diseños se rechazaban lo decidí yo revisando cada versión.
- Para escribir pruebas automáticas a partir de lo que yo quería comprobar en cada pantalla.
- Para consultar la documentación de Flutter en temas muy específicos, como los tamaños y archivos que pide cada plataforma para los íconos de la app en iOS, macOS y web, y la diferencia entre `reduceMotion` y `disableAnimations` en iOS (sección 3.6), el uso del acelerómetro en IOS, permisos especiales para cámara y micrófono en iOS, etc.

Todo lo que entró al repositorio lo probé en el iPhone, la web o macOS, pasó por la revisión de otro integrante en su PR.
