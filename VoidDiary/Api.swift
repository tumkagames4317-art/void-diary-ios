import Foundation

enum ApiError: LocalizedError {
    case http(Int, String)
    case bad(String)
    case expired

    var errorDescription: String? {
        switch self {
        case .http(let code, _):
            if code == 401 || code == 403 { return "доступ запрещён, сессия истекла" }
            if code == 404 { return "метод не найден — сервер мог измениться" }
            if code == 429 { return "слишком много запросов, попробуй позже" }
            if code >= 500 { return "сервер «Моей школы» временно не отвечает" }
            return "сервер вернул ошибку \(code)"
        case .bad(let s): return s
        case .expired: return "сессия истекла, войди заново"
        }
    }
}
