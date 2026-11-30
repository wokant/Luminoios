import Foundation

enum AppRoute: Equatable, Sendable {
    case splash
    case login
    case verifyingContext
    case institutionSelection
    case roleSelection
    case noAuthorizedContext
    case contextError
    case closingSession
    case portal
}

enum PortalDestination: String, Hashable, Sendable {
    case schedule = "Horario"
    case subjects = "Asignaturas"
    case tasks = "Tareas"
    case grades = "Calificaciones"
    case bulletins = "Boletines"
    case attendance = "Asistencia"
    case messages = "Mensajes"
    case notifications = "Notificaciones"
    case events = "Eventos"
    case news = "Noticias"
    case finance = "Tesorería"
    case enrollment = "Matrículas"
    case documents = "Documentos"
    case profile = "Mi perfil"
    case settings = "Configuración"
    case reports = "Reportes académicos"
    case adjustments = "Ajustes"
}
