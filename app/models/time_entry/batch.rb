# Edição em massa de TimeEntries (tabela Detailed do relatório). Aplica as MESMAS
# mudanças a várias entries numa transação só, tudo-ou-nada: se uma entry não valida,
# nada é gravado e o erro dela volta em `error`.
#
# Cada campo tem "não alterar" como default (nil / vazio). Projeto e task aceitam
# NONE pra limpar. A lógica de domínio continua no TimeEntry: mudar o projeto passa
# pelo before_validation (limpa task incompatível, recarimba a rate — Q10/Q16) e uma
# task que não bate com o projeto falha na validação de sempre.
#
# Isolamento (Q23): entries e tags vêm SÓ da bolha do user — ids alheios são
# ignorados em silêncio. Entry rodando fica de fora (o relatório não a mostra — Q57).
class TimeEntry::Batch
  NONE = "none"

  attr_reader :error

  def initialize(user:, ids:, billable: nil, project_id: nil, task_id: nil,
                 replace_description: false, description: nil, add_tag_ids: [], remove_tag_ids: [])
    @user = user
    @ids = Array(ids)
    @billable = billable
    @project_id = project_id
    @task_id = task_id
    @replace_description = replace_description
    @description = description
    @add_tag_ids = Array(add_tag_ids)
    @remove_tag_ids = Array(remove_tag_ids)
  end

  def entries
    @entries ||= @user.time_entries.where(id: @ids).where.not(ended_at: nil).includes(:tags).order(:started_at).to_a
  end

  def save
    TimeEntry.transaction do
      entries.each do |entry|
        entry.assign_attributes(attribute_changes)

        unless entry.save
          @error = I18n.t("reports.bulk.entry_error",
            description: entry.description.presence || I18n.t("tracker.no_description"),
            message: entry.errors.full_messages.to_sentence)
          raise ActiveRecord::Rollback
        end

        entry.tags = (entry.tags + tags_to_add - tags_to_remove).uniq if tags_change?
      end
    end

    @error.nil?
  end

  private
    def attribute_changes
      {}.tap do |changes|
        changes[:billable] = ActiveModel::Type::Boolean.new.cast(@billable) if @billable.present?
        changes[:project_id] = blank_or_id(@project_id) if @project_id.present?
        changes[:task_id] = blank_or_id(@task_id) if @task_id.present?
        changes[:description] = @description.to_s.strip.presence if replace_description?
      end
    end

    def blank_or_id(value)
      value unless value == NONE
    end

    def replace_description?
      ActiveModel::Type::Boolean.new.cast(@replace_description)
    end

    def tags_change?
      tags_to_add.any? || tags_to_remove.any?
    end

    def tags_to_add
      @tags_to_add ||= @user.tags.where(id: @add_tag_ids.compact_blank).to_a
    end

    def tags_to_remove
      @tags_to_remove ||= @user.tags.where(id: @remove_tag_ids.compact_blank).to_a
    end
end
