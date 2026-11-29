# Lumino Study iOS

Base nativa inicial en Swift 6 y SwiftUI. El despliegue mínimo es iOS 17.

## Arquitectura

- `App/`: rutas y composición del árbol de aplicación.
- `Domain/Authentication/`: credenciales, roles móviles permitidos, validación y contratos de repositorio.
- `Data/Authentication/`: repositorios deterministas de arranque e inicio de sesión para demostración.
- `Features/Startup/` y `Features/Login/`: vistas SwiftUI y ViewModel de Login.
- `DesignSystem/`: colores Lumino y componente de logo original.

El login usa exclusivamente `MockLoginRepository`; no llama a LuminoWeb/backend, no crea sesión ni almacena tokens. La cuenta sintética local es `docente@demo.lumino` / `LuminoDemo123!`.

## Ejecutar

Abre `LuminoStudy.xcodeproj`, selecciona el scheme `LuminoStudy` y ejecuta en un simulador iOS 17 o posterior. El arranque muestra Splash y después Login. Para revisar Splash estáticamente, añade `--lumino-hold-splash` a los argumentos de lanzamiento.

Los comandos de compilación usados en MOB.1.1 se registran en el informe central de implementación. Las pruebas de UI requieren un runtime iOS Simulator instalado.
