import 'package:mushukistan_frontend/core/localization/app_strings.dart';
import 'package:mushukistan_frontend/core/localization/auth_message_strings.dart';
import 'package:mushukistan_frontend/core/localization/language_controller.dart';
import 'package:mushukistan_frontend/features/auth/application/auth_controller.dart';

/// The English text the screens show for [state]'s notice.
String? authText(AuthState state) => AuthMessageStrings.forLanguage(
      AppLanguage.english,
      AppStrings.forLanguage(AppLanguage.english),
    ).notice(state.notice);
