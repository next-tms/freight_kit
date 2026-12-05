require 'spec_helper'

describe FreightKit::Carrier do
  describe '#initialize' do
    subject(:carrier_class) { FreightKit::Carriers::SoutheasternFreightLines }

    it { expect { carrier_class.new([]) }.to(raise_error(FreightKit::InvalidCredentialsError, /type\(s\) missing: api/)) }
    it { expect { carrier_class.new([build(:api_credential)]) }.not_to(raise_error) }
    it { expect { carrier_class.new(build(:api_credential)) }.not_to(raise_error) }
    it { expect { carrier_class.new(nil) }.to(raise_error(ArgumentError, /must be a Credential/)) }
    it { expect { carrier_class.new(['api']) }.to(raise_error(ArgumentError, /must be a Credential/)) }
  end

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, references:) }

    let(:carrier) do
      results = self.results

      Class.new(described_class) { define_method(:search_reference) { |reference, **| results.fetch(reference, []).map(&:dup) } }.new([])
    end
    let(:destination) { location('84101') }
    let(:references) { { bol_number: ['68408', ' 68408 '], po_number: 'BOL1' } }
    let(:results) do
      {
        '68408' => [result('5056493', '84101', bol_number: '68408'), result('9999999', '30301', bol_number: '68408')],
        'BOL1' => [result('5056493', '84101', bol_number: '68408'), result('7777777', '84101', bol_number: 'BOL1')]
      }
    end

    def location(postal_code) = FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code:)

    def result(tracking_number, postal_code, **references)
      FreightKit::SearchResult.new(destination: location(postal_code), references:, tracking_number:)
    end

    it { expect(carrier.class.find_shipment_implemented?).to(be(true)) }
    it { expect(described_class.find_shipment_implemented?).to(be(false)) }
    it { expect(described_class.find_shipment_public?).to(be(false)) }
    it { expect(search_response.candidates.map(&:tracking_number)).to(eq(['5056493'])) }
    it { expect(search_response.error).to(be_nil) }
    it { expect(search_response.result).to(have_attributes(matched_references: ['68408', 'BOL1'], tracking_number: '5056493')) }

    context 'with an error' do
      let(:carrier) { Class.new(described_class) { define_method(:search_reference) { |*, **| raise FreightKit::ResponseError } }.new([]) }

      it { expect(search_response).to(have_attributes(candidates: [], error: be_a(FreightKit::ResponseError), result: nil)) }
    end

    context 'with an unknown label' do
      let(:references) { { load_id: '68408' } }

      it { expect { search_response }.to(raise_error(ArgumentError, /unknown labels load_id/)) }
    end

    context 'with unlabeled references' do
      subject(:search_response) { carrier.find_shipment(destination:, origin: location('98101'), references: ['PO# 68408']) }

      let(:results) do
        both = FreightKit::SearchResult.new(destination:, origin: location('98101'), tracking_number: '5056493')

        { '68408' => [both, result('7777777', '84101')] }
      end

      it { expect(search_response.candidates.map(&:tracking_number)).to(eq(['5056493'])) }
    end

    context 'when candidates tie' do
      let(:results) { { '68408' => [result('5056493', '84101', bol_number: '68408'), result('7777777', '84101', bol_number: '68408')] } }

      it { expect(search_response).to(have_attributes(error: be_a(FreightKit::AmbiguousShipmentError), result: nil)) }
      it { expect(search_response.candidates.size).to(eq(2)) }
    end

    context 'without locations' do
      subject(:search_response) { carrier.find_shipment(references: ['68408']) }

      it { expect { search_response }.to(raise_error(ArgumentError, /pass `destination` or `origin`/)) }
    end

    context 'without matches' do
      let(:destination) { location('10001') }

      it { expect(search_response).to(have_attributes(candidates: [], error: be_a(FreightKit::ShipmentNotFoundError), result: nil)) }
    end
  end
end
