import ApelinCore
import UIKit

extension UIViewController {
    func revealInFilza(path: String) {
        guard let url = FilzaURL.viewURL(for: path) else { return }
        UIApplication.shared.open(url) { [weak self] opened in
            guard !opened else { return }
            self?.presentConfirmation(
                title: String.LocalizationValue(String(localized: "Install Fila").replacingOccurrences(of: "Fila", with: "Filza")),
                message: "Install or update the required app with your preferred package manager, then try again.",
                confirmTitle: "Open Irisin",
            ) {
                guard let irisin = URL(string: "irisin://package/com.tigisoftware.filza64bit") else { return }
                UIApplication.shared.open(irisin)
            }
        }
    }
}
