# Lumino Study iOS

Base nativa inicial en Swift 6 y SwiftUI. El despliegue mínimo es iOS 17.

## Arquitectura

- `App/`: rutas y composición del árbol de aplicación.
- `Domain/Authentication/`: credenciales, sesión de dominio, roles móviles permitidos y contratos de repositorio.
- `Data/Authentication/`: coordinación de sesión, almacenamiento seguro del refresh token y servicio remoto.
- `Networking/`: configuración de ambientes, cliente HTTP async/await, errores tipados y DTOs de autenticación.
- `Features/Startup/` y `Features/Login/`: vistas SwiftUI y ViewModel de Login.
- `DesignSystem/`: tokens de color y logo vectorial original con variantes claro/oscuro.

El login usa los contratos móviles de LuminoWeb para `POST /auth/mobile/login`, `POST /auth/refresh`, `POST /auth/mobile/logout`, `POST /auth/logout-all` y `GET /auth/me`. El refresh token activo se conserva en Keychain; los refresh tokens pendientes de revocación usan una cola Keychain separada y con vencimiento. El access token vive solo en memoria y se renueva antes de expirar usando `expiresIn` del servidor. Los roles permitidos son `STUDENT`, `GUARDIAN` y `TEACHER`, validados también por el backend. No hay credenciales sintéticas de producto; el fixture de UI tests se activa únicamente en builds Debug.

Development apunta al runtime sintético local PR #84 `http://127.0.0.1:3213/api/v1` y habilita exclusivamente la excepción ATS local. Staging y Production no permiten HTTP. Las credenciales de las pruebas locales se guardan fuera del repositorio en un archivo con permisos restringidos; nunca se deben copiar ni registrar en logs.

## Ejecutar

Abre `LuminoStudy.xcodeproj`, selecciona el scheme `LuminoStudy` y ejecuta en un dispositivo virtual iOS 17 o posterior administrado desde **Device Hub** (Xcode > Open Developer Tool > Device Hub). En Xcode 27, Device Hub es la herramienta de Apple para administrar y ejecutar apps en los dispositivos virtuales; no busques `Simulator.app` como instalación separada. Conserva los datos del dispositivo virtual y no reinstales Xcode ni descargues runtimes para resolver errores que solo aparezcan en un contexto restringido. El arranque muestra Splash y después Login. Para revisar Splash estáticamente, añade `--lumino-hold-splash` a los argumentos de lanzamiento.

El informe central de MOB.1.2 registra contratos, configuración, limitaciones, validaciones y evidencia de Splash/Login en claro y oscuro. Las pruebas UI requieren un runtime iOS disponible en Device Hub.
