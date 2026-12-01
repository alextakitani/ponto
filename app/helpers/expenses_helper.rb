module ExpensesHelper
  # Valor do campo `amount` nos forms de despesa, em pt-BR ("100,00") — casa com o
  # parser do model (AmountParser). nil = campo vazio.
  def amount_field_value(record)
    if record.amount_cents && record.currency.present?
      amount = Money.new(record.amount_cents, record.currency).amount
      I18n.with_locale(:"pt-BR") { number_with_precision(amount, precision: 2, delimiter: ".", separator: ",") }
    end
  end

  # De onde veio o valor convertido: "US$ 100,00 × 0,91794" (ou só a origem, se o
  # valor foi corrigido à mão e a cotação deixou de explicá-lo).
  def expense_source_note(expense)
    source = Money.new(expense.source_amount_cents, expense.source_currency).format
    if expense.exchange_rate
      t("expenses.source_note_with_rate", source: source, rate: number_with_precision(expense.exchange_rate, precision: 5, strip_insignificant_zeros: true))
    else
      t("expenses.source_note", source: source)
    end
  end

  # Caminho do relatório de onde o usuário veio (pra voltar com período/filtros):
  # o `return_to` do link, senão o referer. Só caminho do próprio relatório.
  def expense_return_to
    path = params[:return_to].presence || (URI(request.referer.to_s).request_uri if request.referer)
    path.to_s.start_with?("/reports") ? path.to_s : reports_path
  rescue URI::InvalidURIError
    reports_path
  end
end
