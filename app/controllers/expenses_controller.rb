# Despesas do mês (Q81). Nascem só pelo RecurringExpensesJob; aqui o usuário corrige
# o valor (ou digita o pendente) e apaga — apagar = pular o mês (a marca d'água da
# regra não a recria). Index/show servem a API JSON (Q73); a tela vive no relatório.
class ExpensesController < ApplicationController
  layout "app"

  before_action :set_expense, only: %i[show edit update destroy]

  def index
    authorize! Expense, to: :index?
    @expenses = authorized_scope(Expense.all).includes(:client).order(spent_on: :desc, id: :desc)
    @expenses = @expenses.where(client_id: params[:client_id]) if params[:client_id].present?
    @expenses = @expenses.where(spent_on: params[:from]..) if params[:from].present?
    @expenses = @expenses.where(spent_on: ..params[:to]) if params[:to].present?

    respond_to do |format|
      format.html { redirect_to reports_path }
      format.json { @expenses = paginate_json(@expenses); render :index }
    end
  end

  def show
    respond_to do |format|
      format.html { redirect_to reports_path }
      format.json { render :show }
    end
  end

  def edit
  end

  def update
    if @expense.update(expense_params)
      respond_to do |format|
        format.html { redirect_to return_path, notice: t("expenses.update.updated") }
        format.json { render :show }
      end
    else
      respond_to do |format|
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: { errors: @expense.errors.full_messages }, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @expense.destroy!

    respond_to do |format|
      format.html { redirect_back_or_to reports_path, notice: t("expenses.destroy.destroyed") }
      format.json { head :no_content }
    end
  end

  private
    def set_expense
      @expense = authorized_scope(Expense.all).find(params[:id])
      authorize! @expense
    end

    def expense_params
      params.require(:expense).permit(:description, :amount, :amount_cents)
    end

    # Volta pro relatório de onde veio (com período/filtros). Só aceita caminho do
    # próprio relatório — nada de redirect aberto.
    def return_path
      params[:return_to].to_s.start_with?("/reports") ? params[:return_to] : reports_path
    end
end
