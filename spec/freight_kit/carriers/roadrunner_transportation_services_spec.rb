require 'spec_helper'

describe FreightKit::Carriers::RoadrunnerTransportationServices do
  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[website])) }
  it { expect(described_class.us_mc_number).to(eq(170_247)) }

  describe '#find_shipment' do
    subject(:search_response) { carrier.find_shipment(destination:, origin:, references: { pickup_number: '36999646' }) }

    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :website, username: 'user', password: 'pass')]) }
    let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '33182') }
    let(:origin) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '90031') }
    let(:response) { instance_double(FreightKit::HTTPClient::Response, body: { SearchResults: [{ Shipment: shipment }] }.to_json, code: 200) }
    let(:url) { 'https://webservices.rrts.com/TrackWebApi/api/values/36999646' }

    let(:shipment) do
      {
        BOLNumber: '',
        Comments: [{ ActivityCode: 'PU', StatusDateTime: '2026-07-31T13:42:00' }],
        Consignee: { City: 'MIAMI', PostalCode: '33182', State: 'FL' },
        DeliveredDateTime: '2026-08-10T16:31:00',
        OrderNumber: '36999646',
        Origin: { City: 'LOS ANGELES', PostalCode: '90031', State: 'CA' },
        PickupNumber: '36999646',
        PONumber: '802775 00',
        ProNumber: '632304614',
        Weight: 84
      }
    end

    before do
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(response))
      search_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with(url, proxy_url: nil)) }
    it { expect(search_response.error).to(be_nil) }
    it { expect(search_response.result).to(have_attributes(delivered_on: Date.new(2026, 8, 10), picked_up_on: Date.new(2026, 7, 31))) }
    it { expect(search_response.result.references).to(include(pickup_number: ['36999646'], po_number: ['802775 00'])) }
    it { expect(search_response.result).to(have_attributes(tracking_number: '632304614', weight: Measured::Weight.new(84, :pounds))) }

    context 'without the shipment' do
      let(:shipment) { { DeliveredDateTime: '0001-01-01T00:00:00', PickupNumber: 'Not Found', ProNumber: 'Not Available' } }

      it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
    end
  end

  describe '#pod' do
    subject(:document_response) { carrier.pod('634050652') }

    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :website, username: 'user', password: 'pass')]) }
    let(:jpeg) { "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00".b }
    let(:png) { "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR".b }
    let(:query) { { appIDEncoded: '', imageType: 'POD', isRevOnly: false, proNumber: '634050652' } }
    let(:response) { instance_double(FreightKit::HTTPClient::Response, body: html, code: 200) }
    let(:url) { 'https://tools.rrts.com/LTLTrack/TrackingShipment/ViewDocument' }

    let(:html) do
      <<~HTML
        <div class="modal-body">
          <img src="data:image/jpg;base64,#{Base64.strict_encode64(png)}" />
          <img src="data:image/jpg;base64,#{Base64.strict_encode64(jpeg)}" />
        </div>
      HTML
    end

    let(:parts) do
      [
        FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: png),
        FreightKit::DocumentResponse::Part.new(content_type: 'image/jpeg', data: jpeg)
      ]
    end

    before do
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(response))
      document_response
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with(url, proxy_url: nil, query:)) }
    it { expect(document_response).to(have_attributes(error: nil, parts:)) }

    context 'when the request fails' do
      subject(:document_response) { nil }

      let(:response) { instance_double(FreightKit::HTTPClient::Response, body: 'Error', code: 500) }

      it { expect { carrier.pod('634050652') }.to(raise_error(FreightKit::HTTPError)) }
    end

    context 'without the document' do
      let(:html) { '<div class="modal-body"></div>' }

      it { expect(document_response).to(have_attributes(error: be_a(FreightKit::DocumentNotFoundError), parts: [])) }
    end
  end

  describe '#scanned_bol' do
    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :website, username: 'user', password: 'pass')]) }
    let(:response) { instance_double(FreightKit::HTTPClient::Response, body: '<div class="modal-body"></div>', code: 200) }

    before do
      allow(FreightKit::HTTPClient).to(receive(:get).and_return(response))
      carrier.scanned_bol('634050652')
    end

    it { expect(FreightKit::HTTPClient).to(have_received(:get).with(anything, proxy_url: nil, query: include(imageType: 'BOL'))) }
  end
end
