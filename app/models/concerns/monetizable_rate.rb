# Rate faturável/hora (Ruby puro, Q11/Q42) compartilhada por Client e Project — o
# writer `rate=` e o parser vivem AQUI em vez de duplicados em cada model.
#
# ⚠️ NÃO incluir no TimeEntry (Fase 3): este concern é pra rate EDITÁVEL pelo usuário
# (parser de form). O snapshot do TimeEntry (Q10/Q11) é CONGELADO no before_save a
# partir de `project.effective_rate_cents` — colunas locais próprias, sem writer de
# form. É o terceiro caminho, de propósito.
#
# Por que NÃO deixamos o money-rails validar/parsear (`disable_validation: true`):
# o validator dele segue o locale do REQUEST (`Money.locale_backend = :i18n`) e, sob
# o locale default :pt-BR, lê nosso decimal canônico "150.00" como MILHAR e rejeita
# com :invalid_currency — cujo render estoura I18n::MissingTranslationData → 500 pro
# usuário pt-BR digitando o formato que o placeholder anuncia. O parsing e a validação
# da rate são NOSSOS e 100% independentes de locale.
#
# ⚠️ Ordem de atribuição: NÃO resolvemos cents no writer (senão `rate="150"` com a
# currency ainda default calcularia cents na moeda ERRADA se a currency chegar depois
# — ex.: JSON manda `{rate, currency}` nessa ordem). Guardamos a AMOUNT crua (BigDecimal)
# e convertemos pra cents só no `before_validation`, quando a currency já é a definitiva.
# Assim o resultado independe da ordem em que rate e currency foram atribuídas.
module MonetizableRate
  extend ActiveSupport::Concern

  included do
    # Dinheiro em Ruby puro. NUNCA serializar o objeto Money cru em JSON — as views
    # expõem `rate_cents` (int) + `currency` (string). allow_nil = "sem taxa" (legítimo).
    # ⚠️ `monetize` define seu PRÓPRIO `rate=` num módulo (DynamicMoneyAttributes) que
    # entra ACIMA deste concern na cadeia de ancestrais. Por isso NÃO definimos `rate=`
    # como método de módulo (perderia pro do gem) — sobrescrevemos DEPOIS, direto na
    # classe (via `define_method` no included), garantindo que o NOSSO writer vença.
    monetize :rate_cents, allow_nil: true, with_model_currency: :currency, disable_validation: true

    # Rate vinda como STRING (o form interno é SEMPRE pt-BR: "150,00"), Numeric ou Money.
    # Só guardamos a intenção aqui; a conversão pra cents acontece no before_validation
    # (quando a currency já é a definitiva) → resultado independe da ORDEM de atribuição.
    define_method(:rate=) do |value|
      @rate_input_invalid = false
      @rate_amount = nil
      @rate_cents_override = nil

      case value
      when nil, ""
        @rate_amount = nil
      when Money
        # Money já traz a própria currency resolvida → grava cents direto (sem depender
        # da currency do model, então não há ambiguidade de ordem).
        @rate_cents_override = value.cents
      when Numeric
        @rate_amount = BigDecimal(value.to_s)
      else
        if amount = parse_rate_amount(value.to_s)
          @rate_amount = amount
        else
          @rate_input_invalid = true
        end
      end
    end

    before_validation :resolve_rate_cents
    validate :rate_amount_parseable
  end

  private
    # Converte a amount crua guardada em cents, usando a currency JÁ definitiva do
    # model (roda no before_validation). Só toca `rate_cents` quando houve atribuição
    # de rate — assim carregar um record do banco e revalidar não zera a rate existente.
    def resolve_rate_cents
      if defined?(@rate_cents_override) && @rate_cents_override
        self.rate_cents = @rate_cents_override
      elsif defined?(@rate_amount)
        assign_rate_amount(@rate_amount)
      end
    end

    # Grava uma amount BigDecimal como cents (HALF_UP no centavo, como o resto do app),
    # na currency corrente do model. nil = sem taxa. Negativa é rejeitada (taxa
    # faturável não é negativa) — vira input inválido.
    def assign_rate_amount(amount)
      if amount.nil?
        self.rate_cents = nil
      elsif amount.negative?
        @rate_input_invalid = true
      else
        self.rate_cents = Money.from_amount(amount, rate_currency).cents
      end
    end

    # Currency que define a SUBUNIDADE ao converter amount→cents (JPY 0 casas, BRL 2).
    # Client TEM coluna `currency`; Project herda a do cliente OU cai no default (a
    # moeda mora no Client — Q42). Cada model define `rate_currency` conforme sua fonte;
    # o default aqui usa `currency` se o model tiver a coluna, senão o default global.
    def rate_currency
      if respond_to?(:currency) && currency.present?
        currency
      else
        Money.default_currency
      end
    end

    # Parser independente de locale — mora no AmountParser (compartilhado com as
    # despesas, Q81).
    def parse_rate_amount(raw)
      AmountParser.parse(raw)
    end

    # Entrada de rate que não parseou vira erro de domínio com a mensagem PT literal
    # do projeto (nunca a chave :not_a_number/:invalid_currency do money-rails, que
    # nem tem tradução pt-BR → estouraria I18n::MissingTranslationData → 500).
    def rate_amount_parseable
      errors.add(:rate, :invalid_rate) if @rate_input_invalid
    end
end
