module FreightKit
  module Rateable
    def find_rates(shipment:)
      begin
        validate_packages(shipment.packages, @tariff)
      rescue UnserviceableError => e
        return RateResponse.new(error: e)
      end

      request = build_rate_request(shipment:)

      # For SOAP APIs, the :action parameter is required
      response = commit(:rates, request) if method(:commit).parameters.count == 2
      response ||= commit(request)

      rate_response = response.is_a?(RateResponse) ? response : parse_rate_response(shipment:, response:)
      add_tariff_overlength_fees(rate_response, shipment)
    rescue FreightKit::InvalidCredentialsError => e
      rate_response = RateResponse.new(request:, response:)
      rate_response.error = e

      rate_response
    end

    private

    # Adds the tariff's overlength fees to each rate when the carrier's API does not price them.
    def add_tariff_overlength_fees(rate_response, shipment)
      return rate_response unless self.class.overlength_fees_require_tariff?

      cents = shipment.packages.sum { |package| overlength_fee(@tariff, package) }
      return rate_response if cents.zero?

      rate_response.rates&.each { |rate| rate.prices = [*rate.prices, Price.new(blame: :tariff, cents:, description: 'Overlength fees')] }
      rate_response
    end
  end
end
