import ApelinProtocol
import Then
import UIKit

final class ProviderKeyFormController: FormTableController {
    var onSubmit: (([AgentSignInField: String]) -> Void)?
    var onSwitchMethod: ((AgentSignInMethod) -> Void)?
    @objc dynamic var isSubmitting = false {
        didSet {
            if isViewLoaded {
                updateSubmit()
            }
        }
    }

    /// Every field the provider asks for, in form order, minus the model (chosen after sign-in).
    private let keys: [SignInProgress.KeyField]
    private let alternatives: [AgentSignInMethod]
    private let initialValues: [String: String]
    private var fields: [AgentSignInField: UITextField] = [:]
    /// Keep the wrapper cell with its field when the form is re-rendered.
    private var fieldCells: [AgentSignInField: UITableViewCell] = [:]
    /// Fields shown as a picker rather than a text field, with the values it offers.
    private var pickers: [AgentSignInField: [String]] = [:]
    private var selection: [AgentSignInField: String] = [:]

    private var textKeys: [SignInProgress.KeyField] {
        keys.filter { pickers[$0.field] == nil }
    }

    @objc dynamic lazy var submitItem = UIBarButtonItem.text(String(localized: "Fetch Models")) { [weak self] in self?.submit() }.then {
        $0.tintColor = .tintColor
        $0.accessibilityLabel = String(localized: "Fetch Models")
    }

    init(keys: [SignInProgress.KeyField], alternatives: [AgentSignInMethod], initialValues: [String: String] = [:]) {
        self.keys = keys.filter { $0.field != .defaultModel }
        self.alternatives = alternatives
        self.initialValues = initialValues
        super.init()
        for key in self.keys {
            guard let choices = key.choices, !choices.isEmpty else { continue }
            pickers[key.field] = choices
            let saved = initialValues[key.field.rawValue] ?? key.defaultValue
            selection[key.field] = saved.flatMap { choices.contains($0) ? $0 : nil } ?? choices.first
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.keyboardDismissMode = .interactive
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
        render(animatingDifferences: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !isSubmitting, let first = textKeys.first {
            fields[first.field]?.becomeFirstResponder()
        }
    }

    private func render(animatingDifferences: Bool) {
        var sections: [FormSection] = keys.map { key in
            guard pickers[key.field] == nil else { return pickerSection(for: key) }
            let index = textKeys.firstIndex { $0.field == key.field } ?? 0
            // Reuse the field and its wrapper cell across renders so a protocol change keeps both the text and its table attachment.
            let field = fields[key.field] ?? UITextField.formField(
                placeholder: key.placeholder ?? (key.required ? key.field.title : String(localized: "\(key.field.title) (Optional)")),
                accessibilityLabel: key.field.title, text: initialValues[key.field.rawValue] ?? key.defaultValue,
                secure: key.secure, keyboard: key.field == .baseURL ? .URL : .asciiCapable,
                contentType: key.field == .baseURL ? .URL : nil, returnKey: index == textKeys.count - 1 ? .go : .next,
                onChange: { [weak self] in self?.updateSubmit() }, onReturn: { [weak self] in self?.advance(from: index) },
            )
            fields[key.field] = field
            let cell = fieldCells[key.field] ?? UITableViewCell.formField(field)
            fieldCells[key.field] = cell
            return FormSection("field.\(key.field.rawValue)", header: key.field.title, rows: [
                .view("field.\(key.field.rawValue)", cell: cell) { [weak field] in field?.becomeFirstResponder() },
            ])
        }
        if !alternatives.isEmpty {
            sections.append(FormSection("methods", rows: alternatives.map { method in
                .action("method.\(method.rawValue)", title: method.switchTitle) { [weak self] in
                    if let self, !isSubmitting {
                        onSwitchMethod?(method)
                    }
                }
            }))
        }
        updateSubmit()
        apply(sections, animatingDifferences: animatingDifferences)
    }

    /// A field with a fixed set of values, shown as a row that opens the list on tap.
    private func pickerSection(for key: SignInProgress.KeyField) -> FormSection {
        let value = selection[key.field].map(OpenAICompatibleProtocol.title(of:)) ?? key.field.title
        return FormSection("field.\(key.field.rawValue)", header: key.field.title, rows: [
            .value(
                "field.\(key.field.rawValue).value", title: value, accessory: .disclosureIndicator,
                a11y: FormAccessibility(label: key.field.title, value: value, traits: .button),
                onSelect: { [weak self] in self?.choose(key) },
            ),
        ])
    }

    private func choose(_ key: SignInProgress.KeyField) {
        guard !isSubmitting, let choices = pickers[key.field] else { return }
        let sheet = UIAlertController(title: key.field.title, message: nil, preferredStyle: .actionSheet)
        for choice in choices {
            let title = OpenAICompatibleProtocol.title(of: choice) + (choice == selection[key.field] ? " ✓" : "")
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self else { return }
                self.selection[key.field] = choice
                self.render(animatingDifferences: false)
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = tableView
            popover.sourceRect = CGRect(x: tableView.bounds.midX, y: tableView.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    private var values: [AgentSignInField: String] {
        // Preserve saved defaultModel while editing key/endpoint fields.
        var result = selection
        if let defaultModel = initialValues[AgentSignInField.defaultModel.rawValue] {
            result[.defaultModel] = defaultModel
        }
        return result.merging(fields.mapValues { $0.text ?? "" }) { _, edited in edited }
    }

    @objc private dynamic var isReady: Bool {
        keys.allSatisfy { key in
            pickers[key.field] != nil
                ? selection[key.field] != nil
                : !key.required || !(fields[key.field]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    @objc private dynamic func updateSubmit() {
        submitItem.isEnabled = isReady && !isSubmitting
        fields.values.forEach { $0.isEnabled = !isSubmitting }
    }

    @objc private dynamic func advance(from index: Int) {
        if index + 1 < textKeys.count {
            fields[textKeys[index + 1].field]?.becomeFirstResponder()
        } else {
            submit()
        }
    }

    @objc private dynamic func submit() {
        guard isReady, !isSubmitting else { return }
        view.endEditing(true)
        onSubmit?(values)
    }
}
