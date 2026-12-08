module FreightKit
  module Carriers
    class STG < Platforms::CarrierLogistics
      class << self
        def check_mailing_addresses
          [
            Address.new(
              city: 'Walnut',
              country: Countries.find_by(iso31661_alpha2: 'US'),
              id: '0d8533a9-f096-456d-905b-38b509f6b06d',
              postal_code: '91789',
              region_abbreviation: 'CA',
              street: '20405 Business Parkway'
            )
          ]
        end

        def id = '27e76a5e-0281-4b7e-8473-188de9159ab5'

        def mappable_accessorials
          {
            amusement_park_delivery: 'NONCOMM',
            amusement_park_pickup: 'NONCMPU',
            appointment_delivery: 'NOT',
            athletic_facility_delivery: 'NONCOMM',
            athletic_facility_pickup: 'NONCMPU',
            cemetery_delivery: 'NONCOMM',
            cemetery_pickup: 'NONCMPU',
            church_delivery: 'NONCOMM',
            church_pickup: 'NONCMPU',
            construction_delivery: 'NONCOMM',
            construction_pickup: 'NONCMPU',
            dock_dropoff: 'NONCOMM',
            dock_pickup: 'NONCMPU',
            farm_delivery: 'NONCOMM',
            farm_pickup: 'NONCMPU',
            fitness_center_delivery: 'NONCOMM',
            fitness_center_pickup: 'NONCMPU',
            golf_course_delivery: 'NONCOMM',
            golf_course_pickup: 'NONCMPU',
            government_delivery: 'NONCOMM',
            government_pickup: 'NONCMPU',
            grocery_store_delivery: 'NONCMPU',
            grocery_store_pickup: 'NONCMPU',
            grocery_warehouse_delivery: 'GROC',
            grocery_warehouse_pickup: 'NONCMPU',
            hospital_delivery: 'NONCOMM',
            hospital_pickup: 'NONCMPU',
            hotel_delivery: 'NONCOMM',
            hotel_pickup: 'NONCMPU',
            inspection_site_delivery: 'NONCOMM',
            inspection_site_pickup: 'NONCMPU',
            jobsite_delivery: 'NONCOMM',
            jobsite_pickup: 'NONCMPU',
            liftgate_delivery: 'LIFTGATE',
            liftgate_pickup: 'LIFTPU',
            mall_delivery: 'NONCOMM',
            mall_pickup: 'NONCMPU',
            marina_delivery: 'NONCOMM',
            marina_pickup: 'NONCMPU',
            military_site_delivery: 'NONCOMM',
            military_site_pickup: 'NONCMPU',
            mine_site_delivery: 'NONCOMM',
            mine_site_pickup: 'NONCMPU',
            motel_delivery: 'NONCOMM',
            motel_pickup: 'NONCMPU',
            nursing_home_delivery: 'NONCOMM',
            nursing_home_pickup: 'NONCMPU',
            park_delivery: 'NONCOMM',
            park_pickup: 'NONCMPU',
            prison_delivery: 'NONCOMM',
            prison_pickup: 'NONCMPU',
            ranch_delivery: 'NONCOMM',
            ranch_pickup: 'NONCMPU',
            reservation_delivery: 'NONCOMM',
            reservation_pickup: 'NONCMPU',
            residential_delivery: 'RESIDENT',
            residential_pickup: 'NONCMPU',
            resort_delivery: 'NONCOMM',
            resort_pickup: 'NONCMPU',
            restaurant_delivery: 'NONCOMM',
            restaurant_pickup: 'NONCMPU',
            school_delivery: 'NONCOMM',
            school_pickup: 'NONCMPU',
            steel_mill_delivery: 'NONCOMM',
            steel_mill_pickup: 'NONCMPU',
            storage_facility_delivery: 'NONCOMM',
            storage_facility_pickup: 'NONCMPU',
            university_delivery: 'NONCOMM',
            university_pickup: 'NONCMPU',
            utility_site_delivery: 'NONCOMM',
            utility_site_pickup: 'NONCMPU'
          }
        end

        def maximum_height = Measured::Length.new(105, :inches)
        def maximum_weight = Measured::Weight.new(10_000, :pounds)
        def minimum_length_for_overlength_fees = Measured::Length.new(8, :feet)
        def name = 'STG'
        def overlength_fees_require_tariff? = false
        def scac = 'FCSY'
        def services = %i[standard]

        def unserviceable_accessorials
          %i[
            airport_delivery
            airport_pickup
            appointment_pickup
            brewery_delivery
            brewery_pickup
            convention_delivery
            convention_pickup
            customs_brokerage
            driver_assist
            early_morning_delivery
            fair_delivery
            fair_pickup
            flatbed_delivery
            flatbed_pickup
            guaranteed_delivery
            guaranteed_delivery_am
            guaranteed_delivery_pm
            inside_delivery
            inside_pickup
            winery_delivery
            winery_pickup
          ]
        end
      end

      API = Platforms::CarrierLogistics::API.deep_merge(
        carrier_code: 'fro',
        endpoints: { notes: '/scripts/@CARRIER_CODE@.pol/boldetail.htm?' },
        use_ssl: { notes: true }
      ).freeze
      NOTE = %r{\A(?<date_time>\d{2}/\d{2}/\d{4} \d{2}:\d{2}) (?<text>.+)\z}
      NOTE_LOCATED = /\ALINE HAUL UNIT CURRENT LOCATION IS (?<city_state>[A-Z][A-Z .'-]*, [A-Z]{2})\b/
      NOTE_TERMINAL = /\A(?:AVAILABLE|COMPLETED TRANSFER) (?<city_state>[A-Z][A-Z .'-]*, [A-Z]{2})\b/

      # Documents

      # Rates

      def build_calculated_accessorials(shipment)
        [].tap do |builder|
          builder << 'AMAZON' if AmazonWarehouse.include?(shipment.destination)

          longest_dimension = shipment.packages.map { |package| [package.length(:in), package.width(:in)].max }.max.ceil

          case longest_dimension
          when (96..143) then builder << 'XTRM8'
          when (144..191) then builder << 'XTRM12'
          when (192..239) then builder << 'XTRM16'
          when (240..323) then builder << 'XTRM20'
          when (324..) then builder << 'XTRM27'
          end
        end
      end

      # Tracking

      # @return [Array<Array(String, String)>] Each note's local date/time and text, oldest first.
      def fetch_notes(tracking_number)
        url = build_url(:notes, query: { language: 'ENGLISH', wbtn: 'PRO', wpro1: tracking_number })
        cell = Nokogiri::HTML(HTTPClient.get(url, proxy_url:).body).at('th:contains("Notes:") + td')
        return [] if cell.nil?

        notes = cell.xpath('text()').filter_map do |node|
          match = NOTE.match(node.text.squish)
          [::Time.strptime(match[:date_time], '%m/%d/%Y %H:%M').to_fs(:db), match[:text]] if match
        end

        notes.reverse
      rescue HTTPX::Error
        []
      end

      def parse_tracking_response(tracking_number, response:)
        tracking_response = super
        return tracking_response if tracking_response.error.present?

        notes = fetch_notes(tracking_number)
        locate_arrivals(tracking_response.shipment_events, notes)
        locate_departures(tracking_response.shipment_events)

        shipment_events = tracking_response.shipment_events + parse_located_events(notes)
        if shipment_events.all? { |event| event.date_time&.date_time_with_zone }
          shipment_events.sort_by! { |event| event.date_time.date_time_with_zone }
        end

        tracking_response.shipment_events = shipment_events
        tracking_response
      end

      # protected

      def locate_arrivals(shipment_events, notes)
        shipment_events.each do |event|
          next if event.type_code != :arrived_at_terminal || event.location.present? || event.date_time.blank?

          local_date_time = event.date_time.local_date_time
          terminal = notes.lazy.filter_map do |note_date_time, text|
            NOTE_TERMINAL.match(text) if note_date_time.to_date >= local_date_time.to_date
          end.first
          next if terminal.nil?

          event.location = parse_api_city_state(terminal[:city_state])
          event.date_time = ::FreightKit::DateTime.new(local_date_time:, location: event.location)
        end
      end

      def locate_departures(shipment_events)
        shipment_events.each_cons(2) do |previous, event|
          next if event.type_code != :departed || event.location.present? || previous.location.blank?

          event.location = previous.location
          next if event.date_time.blank?

          date_time = event.date_time
          event.date_time = ::FreightKit::DateTime.new(
            local_date: date_time.local_date, local_date_time: date_time.local_date_time, location: event.location
          )
        end
      end

      def parse_located_events(notes)
        events = notes.filter_map do |local_date_time, text|
          match = NOTE_LOCATED.match(text)
          next if match.nil?

          location = parse_api_city_state(match[:city_state])
          date_time = ::FreightKit::DateTime.new(local_date_time:, location:)
          next if date_time.date_time_with_zone.nil?

          ShipmentEvent.new(date_time:, location:, type_code: :located)
        end

        events.chunk_while { |a, b| [a.location.city, a.location.province] == [b.location.city, b.location.province] }.map(&:first)
      end

      # Documents

      # Rates
    end
  end
end
