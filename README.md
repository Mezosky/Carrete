# Carrete

Guarda enlaces de video en tu Mac, ordénalos en carpetas y retoma la reproducción donde la dejaste. Carrete está hecha con SwiftUI para macOS 14 o posterior.

![Inicio de Carrete con un video destacado y la fila Seguir viendo](docs/screenshots/inicio.png)

## Biblioteca

Busca por título o autor y alterna entre portadas y lista. Arrastra un video a una carpeta o usa «Mover a» en el menú contextual.

![Biblioteca con carpetas y portadas](docs/screenshots/biblioteca.png)

## Reproducción

- Abre videos de Dailymotion en su reproductor integrado con WebKit.
- Reproduce enlaces directos con AVPlayer, incluidos MP4, M4V, MOV, M3U8, MP3 y M4A.
- Abre otras páginas en una vista web con reglas de bloqueo de contenido.
- Usa la ventana flotante para seguir viendo el video mientras trabajas.

## Descargas

Usa la flecha hacia abajo bajo el reproductor, el menú «…» o el clic derecho sobre
un link. El porcentaje aparece bajo el título. Pulsa la X para cancelar o el icono de
carpeta para mostrar la descarga en Finder.

- Los archivos directos conservan su formato. Los videos compatibles de Dailymotion
  se guardan como MP4 en `~/Movies/Carrete`. Si el nombre existe, se añade un número.
- Al volver a abrir el video, Carrete usa la copia local. Si la borras, vuelve al enlace.
  Quitar un link de la biblioteca conserva el archivo en disco.
- Para Dailymotion se admiten videos bajo demanda con MP4 directo o HLS sin cifrado
  y con pistas combinadas. No se descargan transmisiones en vivo, videos protegidos
  ni enlaces genéricos a listas `m3u8`. Deja la app abierta hasta que termine la descarga.

![Descargas en vista de lista con el progreso de reproducción](docs/screenshots/descargas.png)

## Atajos de teclado

| Teclas | Acción |
| --- | --- |
| `Esc` | Cierra la búsqueda, devuelve el video flotante a su ventana o sale de pantalla completa. Si estás en el reproductor, vuelve a la vista anterior. Desde Biblioteca o Descargas, vuelve a Inicio. |
| `Espacio` o `K` | Pausar o reanudar |
| `←` / `→` | Retroceder o avanzar 5 segundos |
| `J` / `L` | Retroceder o avanzar 10 segundos |
| `↓` / `↑` | Bajar o subir el volumen del video en pasos del 5 % |
| `M` | Silenciar o activar el sonido |
| `F` | Entrar o salir de pantalla completa |
| `⌘[` | Volver desde el reproductor |
| `⌘1` / `⌘2` / `⌘3` | Abrir Inicio, Biblioteca o Descargas |
| `⌘F` | Buscar |
| `⌘N` / `⇧⌘V` | Agregar un enlace o pegarlo directamente |
| `⌃⌘S` | Mostrar u ocultar las carpetas |

Los controles de reproducción funcionan con archivos directos, copias locales y videos de Dailymotion cuando su reproductor permite controlar el video.

## Compilar

Requiere macOS 14+ y Xcode (o las Command Line Tools).

```bash
bash build.sh        # compila, arma build/Carrete.app y la abre
swift run            # alternativa rápida, sin .app
bash build.sh --no-open  # actualiza la app sin interrumpir una sesión abierta
swift test           # pruebas de biblioteca, descargas y atajos
```

También se puede abrir `Package.swift` directamente en Xcode.

## Dónde está cada cosa

| Archivo | Qué hace |
| --- | --- |
| `Models.swift` | Links, carpetas y la biblioteca (JSON en `~/Library/Application Support/Carrete`) |
| `LinkResolver.swift` | Reconoce el tipo de link y pide título/miniatura a la API pública de Dailymotion |
| `Blockers.swift` | Reglas de bloqueo (`WKContentRuleList`) |
| `Players.swift` | Sesión de reproducción (`WKWebView` / `AVPlayerView`), ventana flotante, encuadre y posición |
| `PlaybackKeys.swift` | Atajos del reproductor |
| `Upscaler.swift` | Reescalado en GPU (bicúbico + RCAS) para los reproductores web |
| `Downloads.swift` | Descargas, progreso, cancelación y guardado en disco |
| `DailymotionDownload.swift` | Selección de fuente, descarga de segmentos y exportación a MP4 con AVFoundation |
| `ContentView.swift`, `HomeView.swift` | Navegación, portada destacada, escenas y reproductor |
| `LibraryView.swift` | Biblioteca, búsqueda, carpetas y descargas |
| `Cover.swift` | Caché de portadas y reescalado con Core Image |
| `CarreteMark.swift`, `Scripts/MakeIcon.swift` | Símbolo vectorial e icono de macOS |

## Uso

- En Inicio, usa Continuar para retomar el video o la flecha circular para empezar de nuevo.
- Explorar escenas permite saltar a momentos de un video descargado con duración conocida.
  Las miniaturas se generan en el Mac sin modificar el archivo.
- Usa el menú «…» para cambiar el título o quitar el enlace.
- Las portadas de Dailymotion se guardan en `~/Library/Caches/Carrete/Portadas`.
  Las ampliaciones para la pantalla usan Lanczos y una máscara de enfoque suave.
  El archivo en caché conserva la resolución original.

## Regenerar el icono

```bash
mkdir -p build
swiftc Sources/Carrete/CarreteMark.swift Scripts/MakeIcon.swift -o build/MakeIcon
build/MakeIcon build/Carrete.iconset
iconutil -c icns build/Carrete.iconset -o Support/Carrete.icns
bash build.sh --no-open
```

## Créditos de las capturas

Las capturas muestran una biblioteca de demostración con títulos, duraciones y progreso ficticios. Las imágenes de portada proceden del archivo de la NASA.

- [Saturno](https://images.nasa.gov/details/PIA17172) · NASA/JPL-Caltech/SSI
- [La Tierra desde la Luna](https://images.nasa.gov/details/as08-14-2383) · NASA, William Anders
- [Apolo 11](https://images.nasa.gov/details/as11-40-5903) · NASA, Neil Armstrong
- [Nebulosa de Orión](https://images.nasa.gov/details/PIA01322) · NASA/JPL-Caltech/STScI
- [Descenso de Perseverance](https://images.nasa.gov/details/PIA24428) · NASA/JPL-Caltech
- [Venus](https://images.nasa.gov/details/PIA00271) · NASA/JPL
