require "test_helper"

# Contrato entre a view e o controller Stimulus `datetime-field` (Fizzy #19): o input
# nativo segue sendo a fonte da verdade (name + valor ISO + targets do duration-fields)
# e o espelho de texto nunca é submetido. Se alguém trocar o partial e quebrar isso, o
# formulário passa a mandar data errada (ou nenhuma) pro servidor.

class DatetimeFieldTest < ActionDispatch::IntegrationTest
  setup { sign_in_as("dono@example.com") }

  test "campo de data/hora mantém o input nativo e ganha o espelho de texto" do
    entry = User.find_by(email: "dono@example.com").time_entries.create!(
      started_at: Time.current.beginning_of_day + 9.hours,
      ended_at: Time.current.beginning_of_day + 14.hours + 30.minutes,
      description: "Trabalho"
    )

    get edit_time_entry_path(entry)
    assert_response :success

    # Nativo: fonte da verdade — name e valor ISO preservados, target do controller.
    native = css_select("input[type=datetime-local][name='time_entry[started_at]']").first
    assert native, "input nativo sumiu"
    assert_equal "native", native["data-datetime-field-target"]
    assert_match(/\A\d{4}-\d{2}-\d{2}T09:00:00\z/, native["value"])
    # duration-fields continua enxergando os mesmos alvos.
    assert_select "input[data-duration-fields-target=start]", count: 1
    assert_select "input[data-duration-fields-target=end]", count: 1
    # Espelho: texto, oculto no markup (JS revela), SEM name pra não ir ao servidor.
    assert_select "input[type=text][data-datetime-field-target=text][hidden]" do |inputs|
      assert inputs.all? { |i| i["name"].nil? }, "espelho não pode ter name"
    end
    assert_select "[data-controller=datetime-field][data-datetime-field-format-value=dmy]", count: 2
  end

  test "em inglês o campo declara a ordem mdy" do
    get edit_time_entry_path(
      User.find_by(email: "dono@example.com").time_entries.create!(
        started_at: Time.current.beginning_of_day + 9.hours,
        ended_at: Time.current.beginning_of_day + 10.hours
      ),
      locale: "en"
    )

    assert_select "[data-datetime-field-format-value=mdy]", minimum: 1
  end
end
