require 'spec_helper'

describe FreightKit::SearchResult do
  subject(:search_result) do
    described_class.new(
      delivered_on: Date.new(2026, 12, 1),
      destination: location('81625'),
      matched_references: ['68408'],
      origin: location('90039-1234'),
      picked_up_on: Date.new(2026, 11, 17),
      references: { bol_number: '68408', po_number: ['026837', ''] },
      weight: pounds(224)
    )
  end

  def assess(references: { nil => ['68408'] }, **) = search_result.assess(references:, **)
  def location(postal_code, country = 'US') = FreightKit::Location.new(country: ActiveUtils::Country.find(country), postal_code:)
  def pounds(value) = Measured::Weight.new(value, :pounds)

  describe '.unlabel' do
    it { expect(described_class.unlabel(' PO# 2087007 ')).to(eq('2087007')) }
    it { expect(described_class.unlabel('B/L: 68408')).to(eq('68408')) }
    it { expect(described_class.unlabel('PO12345')).to(eq('PO12345')) }
  end

  describe '#assess' do
    it { expect(assess(destination: location('81625'))).to(be(false)) }
    it { expect(assess(destination: location('81625'), origin: location('90039'))).to(be(true)) }
    it { expect(assess(destination: location('81625'), origin: location('90039'), pickup_on: Date.new(2026, 11, 21))).to(be(false)) }
    it { expect(assess(destination: location('81625'), origin: location('90039'), weight: pounds(10_000))).to(be(true)) }
    it { expect(assess(delivered_on: Date.new(2026, 12, 8), destination: location('81625'), origin: location('90039'))).to(be(false)) }
    it { expect(assess(destination: location('81625'), references: { bol_number: ['68408'] })).to(be(true)) }
    it { expect(assess(destination: location('81625'), references: { po_number: ['PO# 26837'] })).to(be(true)) }
    it { expect(assess(destination: location('81625', 'CA'), references: { bol_number: ['68408'] })).to(be(false)) }
    it { expect(assess(destination: location('81626'), references: { bol_number: ['68408'] })).to(be(false)) }
    it { expect(assess(origin: location('90039'), references: { order_number: ['68408'] })).to(be(false)) }

    context 'without the carrier knowing the locations' do
      subject(:search_result) { described_class.new(references: { bol_number: '68408' }) }

      it { expect(assess(destination: location('81625'), references: { bol_number: ['68408'] })).to(be(false)) }
    end

    context 'with Canadian postal codes' do
      subject(:search_result) { described_class.new(destination: location('m5v 3l9', 'CA'), references: { bol_number: '1' }) }

      it { expect(assess(destination: location('M5V3L9', 'CA'), references: { bol_number: ['1'] })).to(be(true)) }
    end
  end

  describe '#references' do
    it { expect(search_result.references).to(eq(bol_number: ['68408'], po_number: ['026837'])) }
  end

  describe '#score' do
    before do
      assess(destination: location('81625'), pickup_on: Date.new(2026, 11, 18), references: { bol_number: ['68408'] }, weight: pounds(200))
    end

    it { expect(search_result.score).to(eq([1, 1, 1, 1, -0.12])) }
  end
end
