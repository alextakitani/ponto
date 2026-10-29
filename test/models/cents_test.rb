require "test_helper"

class CentsTest < ActiveSupport::TestCase
  test "meio centavo exato sobe (HALF_UP), sem perder precisão na divisão" do
    # 24300 cents/h × 82798 s = 558886,5 cents — a versão com BigDecimal dividia as
    # horas com precisão finita e arredondava pra baixo.
    assert_equal 558_887, Cents.div_half_up(24_300 * 82_798, 3600)
    assert_equal 1, Cents.div_half_up(1800, 3600)
  end

  test "abaixo do meio desce e acima sobe" do
    assert_equal 0, Cents.div_half_up(1799, 3600)
    assert_equal 1, Cents.div_half_up(1801, 3600)
    assert_equal 22_500, Cents.div_half_up(15_000 * 5400, 3600)
  end

  test "negativo arredonda pra longe do zero" do
    assert_equal(-1, Cents.div_half_up(-1800, 3600))
  end
end
