require 'spec_helper'

describe FreightKit::Carriers::WesternRegionalDeliveryService do
  it_behaves_like 'a carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).not_to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).to(be_find_shipment_implemented) }
  it { expect(described_class).to(be_find_shipment_public) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class.required_credential_types).to(eq(%i[website])) }

  context 'with the website' do
    let(:arrived_note) { 'Arrived FULLERTON, CA' }
    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :website, username: 'user', password: 'pass')]) }
    let(:delivered_at) { '11/16/2026 10:30:00 AM' }
    let(:document_count) { 3 }
    let(:image_link) { %(<a href="javascript:__doPostBack('ctl00$cphMain$btnImageYes','')">Yes</a>) }
    let(:login_message) { '' }
    let(:results) { %(<a href="javascript:__doPostBack('ctl00$cphMain$grvInvoice','Select$0')">View</a>) }

    let(:details) do
      <<~HTML
        #{image_link}
        <span id="cphMain_lblActDelivery">#{delivered_at}</span>
        <span id="cphMain_lblShipperCSZ">HACIENDA HEIGHTS, CA 91745</span>
        <span id="cphMain_lblConsCSZ">RIVERTON, UT 84065</span>
        <table id="cphMain_grvLogNotes">
          <tr><th>Date</th><th>Notes</th></tr>
          <tr><td>11/10/2026 8:23:06 PM</td><td>#{arrived_note}</td></tr>
          <tr><td>11/11/2026 12:00:00 AM</td><td>Estimated Delivery Date</td></tr>
          <tr><td>11/16/2026 10:30:00 AM</td><td>Delivered RIVERTON UT</td></tr>
        </table>
      HTML
    end

    def page(action, body = '') = %(<form action="./#{action}"><input type="hidden" name="__VIEWSTATE" value="state" /></form>#{body})

    def response(body, content_type = 'text/html')
      instance_double(FreightKit::HTTPClient::Response, body:, code: 200, content_type:)
    end

    before do
      viewer_index = 0

      allow(FreightKit::HTTPClient).to(receive(:request)) do |verb, url, body: {}, **|
        path = URI.parse(url).path

        case [verb, path]
        in [:get, %r{/images/(\d)\.png}] then response("PNG#{Regexp.last_match(1)}", 'image/png')
        in [:get, '/zDocImages.aspx'] | [:post, '/zDocImages.aspx']
          viewer_index += 1 if verb == :post
          body = %(<span id="cphMain_lblAmount">#{document_count}</span><img id="cphMain_imgImage" src="images/#{viewer_index}.png" />)
          response(page('zDocImages.aspx', body))
        in [:get, '/zLogin.aspx'] then response(page('zLogin.aspx'))
        in [:get, '/zTrack2.aspx'] then response(page('zTrack2.aspx'))
        in [:post, '/zLogin.aspx'] then response(page('zTrack.aspx', login_message))
        in [:post, _] if body['__EVENTTARGET'] == 'ctl00$cphMain$grvInvoice' || body['__EVENTTARGET'].to_s.include?('btnImageYes')
          response(page('zInvoiceDetails.aspx', details))
        in [:post, _] then response(page(path.delete_prefix('/'), results))
        end
      end
    end

    describe '#find_shipment' do
      subject(:search_response) { carrier.find_shipment(destination:, references: { bol_number: '68319' }) }

      let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '84065') }
      let(:details) { "#{super()}<span id=\"cphMain_lblBLNumber\">68319</span><span id=\"cphMain_lblPONumber\">26837</span>" }

      let(:results) do
        <<~HTML
          <table id="cphMain_grvInvoice">
            <tr><th></th><th>Ref #</th><th>PU Date</th><th>Del Date</th><th>Shipper</th><th>Consignee</th><th>Pcs</th><th>Wgt</th><th>Pro #</th></tr>
            <tr>
              <td><a href="javascript:__doPostBack('ctl00$cphMain$grvInvoice','Select$0')">View</a></td>
              <td>68319</td><td>11/9/2026</td><td>11/16/2026</td><td>ACME</td><td>ROE</td><td>2</td><td>1,040</td><td>5515652</td>
            </tr>
          </table>
        HTML
      end

      it { expect(search_response.result).to(have_attributes(delivered_on: Date.new(2026, 11, 16), picked_up_on: Date.new(2026, 11, 9))) }
      it { expect(search_response.result.references).to(eq(bol_number: ['68319'], po_number: ['26837'])) }
      it { expect(search_response.result.origin).to(have_attributes(city: 'Hacienda Heights', postal_code: '91745')) }
      it { expect(search_response.result.tracking_number).to(eq('5515652')) }
      it { expect(search_response.result.weight).to(eq(Measured::Weight.new(1_040, :pounds))) }

      context 'with another customer\'s shipment' do
        let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '10001') }

        it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
      end

      context 'without results' do
        let(:results) { '' }

        it { expect(search_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
      end
    end

    describe '#find_tracking_info' do
      subject(:tracking_response) { carrier.find_tracking_info('5515652') }

      it { expect(tracking_response.destination).to(have_attributes(city: 'Riverton', postal_code: '84065', province: 'UT')) }
      it { expect(tracking_response.origin).to(have_attributes(city: 'Hacienda Heights', postal_code: '91745', province: 'CA')) }
      it { expect(tracking_response.shipment_events.first.location).to(have_attributes(city: 'Fullerton', province: 'CA')) }
      it { expect(tracking_response.shipment_events.map(&:type_code)).to(eq(%i[arrived_at_terminal delivered])) }
      it { expect(tracking_response.status).to(eq(:delivered)) }

      context 'with the shipment at the carrier dock' do
        let(:arrived_note) { 'Arrived at Carrier Dock' }

        it { expect(tracking_response.shipment_events.first.location).to(have_attributes(city: 'Fullerton', province: 'CA')) }
      end

      context 'without the shipment' do
        let(:results) { '' }

        it { expect(tracking_response.error).to(be_a(FreightKit::ShipmentNotFoundError)) }
      end
    end

    describe '#pod' do
      subject(:document_response) { carrier.pod('5515652') }

      it { expect(document_response).to(have_attributes(error: nil, parts: [FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: 'PNG2')])) }

      context 'when not delivered' do
        let(:delivered_at) { '' }

        it { expect(document_response.error).to(be_a(FreightKit::DocumentNotFoundError)) }
      end

      context 'with invalid credentials' do
        subject(:document_response) { nil }

        let(:login_message) { 'Username or password is invalid.' }

        it { expect { carrier.pod('5515652') }.to(raise_error(FreightKit::InvalidCredentialsError)) }
      end

      context 'with one document' do
        let(:document_count) { 1 }

        it { expect(document_response.error).to(be_a(FreightKit::DocumentNotFoundError)) }
      end

      context 'with two documents' do
        let(:document_count) { 2 }

        it { expect(document_response.parts).to(eq([FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: 'PNG1')])) }
      end

      context 'without images' do
        let(:image_link) { '' }

        it { expect(document_response.error).to(be_a(FreightKit::DocumentNotFoundError)) }
      end
    end

    describe '#scanned_bol' do
      subject(:document_response) { carrier.scanned_bol('5515652') }

      it { expect(document_response).to(have_attributes(error: nil, parts: [FreightKit::DocumentResponse::Part.new(content_type: 'image/png', data: 'PNG0')])) }
    end
  end
end
