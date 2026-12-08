require 'spec_helper'

describe FreightKit::Carriers::STG do
  subject(:carrier) { described_class.allocate }

  it_behaves_like 'a carrier'
  it_behaves_like 'a Carrier Logistics platform carrier'

  it { expect(described_class).not_to(be_acts_as_broker) }
  it { expect(described_class).not_to(be_bol_requires_tracking_number) }
  it { expect(described_class).not_to(be_consider_bol_and_pod_documents_same) }
  it { expect(described_class).not_to(be_create_pickup_implemented) }
  it { expect(described_class).to(be_find_rates_implemented) }
  it { expect(described_class).not_to(be_find_rates_with_declared_value) }
  it { expect(described_class).not_to(be_pickup_number_is_tracking_number) }
  it { expect(described_class).to(be_rates_with_excessive_length_fees) }
  it { expect(described_class.minimum_length_for_overlength_fees).to(eq(Measured::Length.new(8, :feet))) }
  it { expect(described_class.required_credential_types).to(eq(%i[api])) }

  describe '#build_calculated_accessorials' do
    subject(:accessorials) { carrier.build_calculated_accessorials(shipment) }

    let(:package) { FreightKit::Package.new(480, { length: 48, width: 40, height: 40 }, :pallet, units: :imperial, quantity: 1) }
    let(:shipment) { FreightKit::Shipment.new(destination:, packages: [package]) }

    context 'with an Amazon warehouse destination' do
      let(:destination) do
        FreightKit::Location.new(
          address1: '22205 E 19th Ave',
          city: 'Aurora',
          country: ActiveUtils::Country.find('US'),
          postal_code: '80019',
          province: 'CO'
        )
      end

      it { is_expected.to(include('AMAZON')) }
    end

    context 'with a 26-foot package' do
      let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '90046') }
      let(:package) { FreightKit::Package.new(480, { length: 312, width: 40, height: 40 }, :pallet, units: :imperial, quantity: 1) }

      it { is_expected.to(include('XTRM20')) }
    end

    context 'with a 27-foot package' do
      let(:destination) { FreightKit::Location.new(country: ActiveUtils::Country.find('US'), postal_code: '90046') }
      let(:package) { FreightKit::Package.new(480, { length: 324, width: 40, height: 40 }, :pallet, units: :imperial, quantity: 1) }

      it { is_expected.to(include('XTRM27')) }
    end

    context 'with another destination' do
      let(:destination) do
        FreightKit::Location.new(
          address1: '7200 Franklin Ave',
          city: 'Los Angeles',
          country: ActiveUtils::Country.find('US'),
          postal_code: '90046',
          province: 'CA'
        )
      end

      it { is_expected.not_to(include('AMAZON')) }
    end
  end

  describe '#find_tracking_info' do
    subject(:tracking_response) { carrier.find_tracking_info('3176892') }

    let(:carrier) { described_class.new([FreightKit::Credential.new(type: :api, username: 'user', password: 'pass')]) }
    let(:locations) { tracking_response.shipment_events.map { |event| [event.type_code, event.location&.city] } }

    let(:notes) do
      <<~HTML
        <table><tr valign="top"><th align="right">Notes:</th><td align="left">12/03/2026 09:03 AVAILABLE NORTH BERGEN, NJ<br />
        12/02/2026 08:27 LINE HAUL UNIT CURRENT LOCATION IS NJ. ETA TO THE UNLOADING TERMINAL IS 12/2 BY 1700.<br />
        11/29/2026 11:03 LINE HAUL UNIT CURRENT LOCATION IS KEARNY, NJ 11/30/26 @ 0700<br />
        11/23/2026 08:48 LINE HAUL UNIT CURRENT LOCATION IS DESERT, NM. ETA TO THE UNLOADING TERMINAL IS 12/2 BY 1700.<br />
        11/22/2026 16:08 LINE HAUL UNIT CURRENT LOCATION IS TUCSON, AZ 11/30/26 @ 0700<br />
        11/22/2026 11:08 LINE HAUL UNIT CURRENT LOCATION IS YUMA, AZ 11/30/26 @ 0700<br />
        11/22/2026 10:03 LINE HAUL UNIT CURRENT LOCATION IS YUMA, AZ 11/30/26 @ 0700<br />
        11/20/2026 09:03 AVAILABLE COMPTON, CA</td></tr></table>
      HTML
    end

    let(:protrace) do
      <<~XML
        <protrace>
          <origcity>Los Angeles</origcity>
          <origstate>CA</origstate>
          <destcity>Hatfield</destcity>
          <deststate>PA</deststate>
          <shiphists>
            <shiphist><histcode>Trailer Departed</histcode><histdate>2026-12-04</histdate><histtime>08:40</histtime><histremarks>En Route</histremarks></shiphist>
            <shiphist><histcode>Trailer Arrived</histcode><histdate>2026-12-02</histdate><histtime>14:48</histtime><histremarks>Unloading Terminal</histremarks></shiphist>
            <shiphist><histcode>Trailer Departed</histcode><histdate>2026-11-21</histdate><histtime>12:00</histtime><histremarks>En Route</histremarks></shiphist>
            <shiphist><histcode>Picked Up</histcode><histdate>2026-11-19</histdate><histtime>12:36</histtime><histremarks>Los Angeles, CA</histremarks></shiphist>
          </shiphists>
        </protrace>
      XML
    end

    def response(body, mime_type)
      content_type = instance_double(HTTPX::ContentType, mime_type:)
      FreightKit::HTTPClient::Response.new(instance_double(HTTPX::Response, body:, content_type:, headers: {}, status: 200))
    end

    before do
      allow(FreightKit::HTTPClient).to(receive(:get)) do |url, **|
        url.include?('boldetail.htm') ? response(notes, 'text/html') : response(protrace, 'text/xml')
      end
    end

    it do
      expect(locations).to(
        eq(
          [
            [:picked_up, 'Los Angeles'],
            [:departed, 'Los Angeles'],
            [:located, 'Yuma'],
            [:located, 'Tucson'],
            [:located, 'Kearny'],
            [:arrived_at_terminal, 'North Bergen'],
            [:departed, 'North Bergen']
          ]
        )
      )
    end

    it { expect(tracking_response.shipment_events.last.date_time.date_time_with_zone).to(eq(Time.utc(2026, 12, 4, 13, 40))) }
    it { expect(tracking_response.status).to(eq(:departed)) }

    context 'when the notes request fails' do
      before { allow(FreightKit::HTTPClient).to(receive(:get).with(/boldetail\.htm/, any_args).and_raise(HTTPX::Error)) }

      it do
        expect(locations).to(eq([[:picked_up, 'Los Angeles'], [:departed, 'Los Angeles'], [:arrived_at_terminal, nil], [:departed, nil]]))
      end
    end

    context 'without notes' do
      let(:notes) { '' }

      it do
        expect(locations).to(eq([[:picked_up, 'Los Angeles'], [:departed, 'Los Angeles'], [:arrived_at_terminal, nil], [:departed, nil]]))
      end
    end
  end
end
