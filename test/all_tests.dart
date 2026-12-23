import 'app_meta_test.dart' as app_meta_test;
import 'config/browser_engine_config_test.dart' as browser_engine_config_test;
import 'models/video_models_test.dart' as video_models_test;
import 'services/ad_blocker_service_test.dart' as ad_blocker_service_test;
import 'services/background_download_service_test.dart' as background_download_service_test;
import 'services/background_media_and_pip_test.dart' as background_media_and_pip_test;
import 'services/scripts_and_services_test.dart' as scripts_and_services_test;
import 'services/settings_storage_vpn_test.dart' as settings_storage_vpn_test;
import 'widgets/downloads_and_converter_test.dart' as downloads_and_converter_test;
import 'widgets/new_tab_page_test.dart' as new_tab_page_test;
import 'widgets/settings_and_vpn_test.dart' as settings_and_vpn_test;

/// Master test suite entrypoint.
/// Run `flutter test` or `flutter test test/all_tests.dart` to execute every
/// model, service, JS injector, and UI widget test across Magic Browser.
void main() {
  app_meta_test.main();
  browser_engine_config_test.main();
  video_models_test.main();
  ad_blocker_service_test.main();
  background_download_service_test.main();
  background_media_and_pip_test.main();
  scripts_and_services_test.main();
  settings_storage_vpn_test.main();
  new_tab_page_test.main();
  downloads_and_converter_test.main();
  settings_and_vpn_test.main();
}
