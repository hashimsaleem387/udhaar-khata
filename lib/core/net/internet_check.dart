// Is there really internet? Asked only AFTER something failed, to tell
// "no internet" apart from "the server was slow or said no".
export 'internet_check_io.dart'
    if (dart.library.js_interop) 'internet_check_web.dart';
