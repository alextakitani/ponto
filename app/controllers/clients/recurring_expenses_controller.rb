module Clients
  # Despesas recorrentes de um cliente (Q81), gerenciadas na tela de edição do
  # cliente. Criação aninhada (`/clients/:client_id/recurring_expenses`), membro raso.
  # HTML + JSON (Q73), escalares no JSON (Q11). Isolamento por bolha (Q23).
  class RecurringExpensesController < ApplicationController
    layout "app"

    before_action :set_client, only: %i[index new create]
    before_action :set_recurring_expense, only: %i[edit update destroy]

    def index
      @recurring_expenses = @client.recurring_expenses.order(:id)

      respond_to do |format|
        format.html { redirect_to edit_client_path(@client) }
        format.json { render :index }
      end
    end

    def new
      @recurring_expense = @client.recurring_expenses.new(currency: @client.currency)
    end

    def edit
    end

    def create
      authorize! RecurringExpense, to: :create?
      @recurring_expense = @client.recurring_expenses.new(recurring_expense_params.merge(user: Current.user))

      if @recurring_expense.save
        respond_to do |format|
          format.html { redirect_to edit_client_path(@client), notice: t("clients.recurring_expenses.create.created") }
          format.json { render :show, status: :created }
        end
      else
        respond_to do |format|
          format.html { render :new, status: :unprocessable_entity }
          format.json { render_errors(@recurring_expense) }
        end
      end
    end

    def update
      if @recurring_expense.update(recurring_expense_params)
        respond_to do |format|
          format.html { redirect_to edit_client_path(@recurring_expense.client), notice: t("clients.recurring_expenses.update.updated") }
          format.json { render :show }
        end
      else
        respond_to do |format|
          format.html { render :edit, status: :unprocessable_entity }
          format.json { render_errors(@recurring_expense) }
        end
      end
    end

    # Apagar a regra para a geração; as despesas já geradas ficam (histórico).
    def destroy
      @recurring_expense.destroy!

      respond_to do |format|
        format.html { redirect_to edit_client_path(@recurring_expense.client), notice: t("clients.recurring_expenses.destroy.destroyed") }
        format.json { head :no_content }
      end
    end

    private
      def set_client
        @client = authorized_scope(Client.all).find(params[:client_id])
        authorize! @client, to: :show?
      end

      def set_recurring_expense
        @recurring_expense = authorized_scope(RecurringExpense.all).find(params[:id])
        authorize! @recurring_expense
      end

      # `amount` = texto do form ("100,00"); `amount_cents` = escalar da API (Q73).
      def recurring_expense_params
        params.require(:recurring_expense).permit(:description, :amount, :amount_cents, :currency)
      end

      def render_errors(record)
        render json: { errors: record.errors.full_messages }, status: :unprocessable_entity
      end
  end
end
