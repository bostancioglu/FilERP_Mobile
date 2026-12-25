import '../auth/authorization_session.dart';

/// "Bildirim Gönder" bölümünü görebilen kullanıcı adları (küçük harfle).
/// Bu liste yalnızca ekranı gizler; gönderim için ayrıca anahtar gerekir.
const bildirimGonderenler = {'demo'};

bool get bildirimGonderebilir {
  final session = AuthorizationSession.instance;
  return session.signedIn &&
      bildirimGonderenler.contains(session.userName.trim().toLowerCase());
}
