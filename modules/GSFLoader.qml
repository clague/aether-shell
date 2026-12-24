import QtQuick
import Quickshell

// Loading the bundled variable font directly avoids enumerating every system font
// (Qt.fontFamilies() costs ~17 ms here) just to discover the family is not installed.
FontLoader {
    source: Quickshell.shellPath("assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
}
