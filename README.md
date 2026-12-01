# 🎮 GameShelf

![GameShelf en el escritorio](screenshot.jpg)

> 🇬🇧 **English** — GameShelf turns the game shortcuts on your Windows desktop into a shelf of official covers, each with the game's logo in its original typography. Hover a cover to enlarge it and, after 3 seconds, watch its trailer. Small buttons open the game folder or uninstall it. It's a single PowerShell script with no dependencies: download the ZIP and double-click **`Iniciar GameShelf.vbs`**. Covers, logos and trailers are fetched at runtime from Steam and Wikipedia; none are bundled. *(The rest of this README is in Spanish.)*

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
- **Botones en cada portada**: 📁 abre la carpeta del juego y 🗑 lo desinstala (Steam, el desinstalador registrado en Windows, el que esté en la carpeta del juego o, como último recurso, manda la carpeta a la Papelera con confirmación).
- **Se actualiza solo**: si instalás un juego y creás su acceso directo, la portada aparece en segundos.
- Estante centrado arriba (o donde quieras con `Ctrl` + arrastrar), opción de ocultar los íconos del escritorio e inicio con Windows.

## 📦 Instalación

1. Descargá el repositorio (**Code → Download ZIP**) y descomprimilo donde quieras.
2. Doble clic en **`Iniciar GameShelf.vbs`**.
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

## 📄 Licencia

[MIT](LICENSE)
