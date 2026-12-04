# 🎮 GameShelf

![GameShelf en el escritorio](screenshot.jpg)

> 🇬🇧 **English** — GameShelf turns the game shortcuts on your Windows desktop into a shelf of official covers, each with the game's logo in its original typography. Hover a cover to enlarge it and, after 3 seconds, watch its trailer. Small buttons open the game folder or uninstall it. It's a single PowerShell script with no dependencies: download the ZIP and double-click **`Iniciar GameShelf.cmd`**. Covers, logos and trailers are fetched at runtime from Steam and Wikipedia (in a background process, so the shelf never freezes); none are bundled. Only names of game folders and shortcuts are ever searched online — never your user name or personal folders. *(The rest of this README is in Spanish.)*

**Un estante gamer para el escritorio de Windows.** GameShelf toma los accesos directos de juegos de tu escritorio y los muestra como portadas oficiales, con el logo del juego en su tipografía original y una vista previa en video al dejar el mouse encima.

Está hecho en PowerShell + WPF, así que **no hace falta instalar nada**: funciona con lo que ya trae Windows 10/11.

---

## ✨ Funciones

- **Detección automática de juegos**: Steam, Epic, GOG, EA, Ubisoft, Battle.net y juegos instalados por fuera de una tienda (carpetas como `C:\Games`, ejecutables de Unreal, etc.).
- **Nombres inteligentes**: si el acceso directo se llama `re4 - Acceso directo` o `SandFall-Win64-Shipping`, saca el nombre real de la carpeta del juego.
- **Portadas oficiales** (formato vertical de Steam) y, si el juego no está en Steam, la carátula desde Wikipedia.
- **Logo oficial del juego** debajo de cada portada, con su tipografía original (Steam, Wikipedia o Wikimedia Commons; también acepta logos propios).
- **Vista previa en video**: dejá el mouse quieto 3 segundos sobre una portada y se reproduce el microtrailer del juego, en bucle y sin sonido.
- **Efecto al pasar el mouse**: la portada se agranda un 50 % y pasa de semitransparente a sólida, con una animación suave.
- **Botones en cada portada**: 📁 abre la carpeta del juego y 🗑 lo desinstala (Steam, el desinstalador registrado en Windows o el que esté en la carpeta del juego; como último recurso ofrece mandar la carpeta a la Papelera, solo si está seguro de que es la carpeta de ese juego y de ningún otro).
- **Se actualiza solo**: si instalás un juego y creás su acceso directo, la portada aparece en segundos.
- Estante centrado arriba (o donde quieras con `Ctrl` + arrastrar), opción de ocultar los íconos del escritorio e inicio con Windows.

## 📦 Instalación

1. Descargá el repositorio (**Code → Download ZIP**) y descomprimilo donde quieras.
2. Doble clic en **`Iniciar GameShelf.cmd`**. La primera vez también crea el acceso **GameShelf** en el menú Inicio.
3. Listo. La primera vez tarda unos segundos porque descarga las portadas, los logos y las fuentes.

> Para que arranque con Windows: clic derecho sobre cualquier portada → **Iniciar con Windows**.

## 🖱️ Uso

| Acción | Qué hace |
|---|---|
| Clic en una portada | Abre el juego |
| Mouse quieto 3 s | Vista previa en video |
| Botón 📁 | Abre la carpeta del juego |
| Botón 🗑 | Desinstala el juego (siempre pide confirmación) |
| `Ctrl` + arrastrar | Mueve el estante |
| Clic derecho | Menú: elegir el juego de una caja, usar imagen o logo propio, quitar del estante, tamaño, columnas, transparencia, vista previa, ocultar íconos del escritorio, inicio con Windows, configuración |

## ⚙️ Configuración

Clic derecho → **Editar configuración…** abre `%LOCALAPPDATA%\GameShelf\config.json`. Al guardarlo, el estante se actualiza solo.

| Opción | Por defecto | Descripción |
|---|---|---|
| `anchoPortada` | `96` | Ancho de cada portada en píxeles |
| `proporcion` | `1.5` | Alto/ancho de la portada (1.5 = formato Steam) |
| `columnas` | `8` | Portadas por fila |
| `escalaHover` | `1.5` | Cuánto se agranda con el mouse encima |
| `opacidad` | `0.72` | Transparencia en reposo (1 = sólida) |
| `alineacion` | `centro-arriba` | `centro-arriba` o `manual` |
| `etiqueta` | `logo` | `logo`, `texto` o `ninguna` |
| `vistaPrevia` | `true` | Video al dejar el mouse quieto |
| `demoraVistaPrevia` | `3` | Segundos antes de que arranque el video |
| `botones` | `true` | Botones de carpeta y desinstalar |
| `buscarEnWeb` | `true` | Buscar portadas y logos en Wikipedia si no están en Steam |
| `excluir` | `[]` | Accesos directos a ignorar |
| `forzar` | `{}` | `"Acceso directo": "Nombre del juego"`, un ID de Steam o la ruta de una imagen |
| `logos` | `{}` | `"Nombre del juego": "URL o ruta de un logo"` |
| `steamGridDbKey` | `""` | Opcional: clave gratuita de [SteamGridDB](https://www.steamgriddb.com) para más portadas y logos |

También tiene un **panel de hardware** opcional (`panelHardware`), que detecta GPU, CPU, placa madre, RAM y discos y los muestra con los logos de cada marca.

## 🔒 Privacidad y seguridad

- **Qué se envía a internet**: solo búsquedas con el nombre de los accesos directos de juegos y de las carpetas del juego (por ejemplo `Resident Evil 4`), a la tienda de Steam, Wikipedia y Wikimedia Commons. **Nunca** se usa tu nombre de usuario de Windows, ni carpetas personales (AppData, Documentos, Descargas…), ni accesos directos a documentos, a programas de Windows o a apps instaladas en tu perfil (Discord, Spotify…). No hay telemetría ni estadísticas.
- **Descargas verificadas**: cada archivo se comprueba antes de usarlo (que sea realmente una imagen, un video o una fuente) y tiene un tamaño máximo. Las fuentes salen de una versión fija de Google Fonts y se verifican con su huella SHA-256.
- **Desinstalar es conservador**: solo ofrece la Papelera si la carpeta lleva el nombre del juego, no es una carpeta "contenedora" (como `Juegos` o `PC`) y no contiene otro juego del estante. Siempre pide confirmación y muestra la ruta.
- **Sin internet** no pasa nada: el estante usa lo que ya tiene guardado y vuelve a intentar cuando haya conexión.

## 🌐 De dónde salen las imágenes

GameShelf **no incluye imágenes de juegos ni de marcas**. Las descarga en tu PC, para uso personal, desde:

- **Steam**: portadas, logos y microtrailers (caché local de Steam y CDN pública).
- **Wikipedia / Wikimedia Commons**: carátulas y logos de juegos que no están en Steam, y logos de marcas de hardware.
- **Google Fonts**: fuentes libres (licencia OFL) para los textos.
- **SteamGridDB** (opcional, con tu clave).

Todo queda guardado en `%LOCALAPPDATA%\GameShelf`. Las portadas, logos y videos son propiedad de sus respectivos dueños.

## 🧰 Requisitos

- Windows 10 u 11
- Windows PowerShell 5.1 (viene incluido)
- Conexión a internet la primera vez (después usa la caché)

## 🗑️ Desinstalar GameShelf

Clic derecho → **Salir**, desmarcá **Iniciar con Windows** y borrá la carpeta del programa y `%LOCALAPPDATA%\GameShelf`. Si ocultaste los íconos del escritorio, volvé a mostrarlos con clic derecho en el escritorio → **Ver → Mostrar iconos del escritorio**.

## 📝 Novedades

**1.1.1** — Ya no queda una ventana negra abierta en Windows 11 con Terminal de Windows (se inicia con `conhost --headless`).

**1.1** — Gracias a la revisión de un usuario de Reddit:
- La Papelera ya no puede tomar una carpeta con varios juegos (por ejemplo `D:\Juegos\PC`) ni proponer el desinstalador de otro juego.
- Las búsquedas en internet ya no incluyen tu nombre de usuario ni carpetas personales.
- Todo lo que usa internet corre en un proceso aparte: la ventana nunca se congela y aparece al instante.
- Sin conexión, las portadas ya no quedan marcadas como inexistentes por 7 días.
- Descargas verificadas (tipo de archivo, tamaño máximo, fuentes con SHA-256) y caché que se limpia sola.
- Sin VBScript ni lecturas del teclado: menos falsos positivos de antivirus.

## 📄 Licencia

[MIT](LICENSE)
