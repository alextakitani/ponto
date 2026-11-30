require "test_helper"

class TimeEntry::BatchTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @project = @user.projects.create!(name: "Proj", rate_cents: 5000)
    @task = @user.tasks.create!(name: "Task", project: @project)
    @first = entry(hour: 9, project: @project, task: @task, description: "Um")
    @second = entry(hour: 11, description: "Dois")
  end

  test "campo vazio não altera; billable muda em todas" do
    assert batch(billable: "false").save

    [ @first, @second ].each(&:reload)
    assert_not @first.billable?
    assert_not @second.billable?
    assert_equal "Um", @first.description
    assert_equal @project, @first.project
    assert_equal @task, @first.task
  end

  test "trocar o projeto limpa a task incompatível e recarimba a rate" do
    other = @user.projects.create!(name: "Outro", rate_cents: 9000)

    assert batch(project_id: other.id.to_s).save

    @first.reload
    assert_equal other, @first.project
    assert_nil @first.task
    assert_equal 9000, @first.rate_cents
  end

  test "NONE limpa projeto e task" do
    assert batch(project_id: TimeEntry::Batch::NONE).save

    @first.reload
    assert_nil @first.project
    assert_nil @first.task
    assert_nil @first.rate_cents
  end

  test "descrição só é substituída quando pedido, inclusive pra vazio" do
    assert batch(description: "Nova").save
    assert_equal "Um", @first.reload.description

    assert batch(replace_description: "1", description: "").save
    assert_nil @first.reload.description
    assert_nil @second.reload.description
  end

  test "tags: adiciona e remove sem mexer nas outras" do
    keep = @user.tags.create!(name: "fica")
    old = @user.tags.create!(name: "sai")
    added = @user.tags.create!(name: "entra")
    @first.tags = [ keep, old ]

    assert batch(add_tag_ids: [ added.id.to_s ], remove_tag_ids: [ old.id.to_s ]).save

    assert_equal %w[entra fica], @first.reload.tags.map(&:name).sort
    assert_equal %w[entra], @second.reload.tags.map(&:name)
  end

  test "entries e tags de outro user são ignoradas" do
    stranger = create_user(email: "other@example.com")
    foreign_entry = stranger.time_entries.create!(started_at: 1.day.ago, ended_at: 1.day.ago + 1.hour)
    foreign_tag = stranger.tags.create!(name: "alheia")

    assert batch(ids: [ @first.id, foreign_entry.id ], billable: "false", add_tag_ids: [ foreign_tag.id.to_s ]).save

    assert foreign_entry.reload.billable?
    assert_empty @first.reload.tags
    assert_not @first.billable?
  end

  test "entry rodando fica de fora" do
    running = @user.time_entries.create!(started_at: 10.minutes.ago)

    assert batch(ids: [ running.id ], billable: "false").save
    assert running.reload.billable?
  end

  test "tudo ou nada: uma entry inválida desfaz o lote inteiro" do
    # A task do @project não serve pra entry sem projeto (@second).
    result = batch(billable: "false", task_id: @task.id.to_s)

    assert_not result.save
    assert_match "Dois", result.error
    assert @first.reload.billable?
    assert @second.reload.billable?
  end

  private
    def entry(hour:, **attributes)
      started_at = Time.utc(2026, 11, 2, hour)
      @user.time_entries.create!(started_at: started_at, ended_at: started_at + 1.hour, **attributes)
    end

    def batch(ids: [ @first.id, @second.id ], **changes)
      TimeEntry::Batch.new(user: @user, ids: ids, **changes)
    end
end
