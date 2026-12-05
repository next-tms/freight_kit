module FreightKit
  # Represents the response to a {FreightKit::Carrier#find_shipment} call.
  #
  # @!attribute candidates
  #   @return [Array<FreightKit::SearchResult>] The shipments that pass the rules, best match first.
  #
  # @!attribute result
  #   @return [FreightKit::SearchResult, nil] The one shipment that matches best.
  class SearchResponse < Response
    attr_accessor :candidates, :result
  end
end
