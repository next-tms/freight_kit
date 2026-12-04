module FreightKit
  # Represents the response to calls:
  #   - {FreightKit::Carrier#bol}
  #   - {FreightKit::Carrier#invoice}, as an {InvoiceResponse}
  #   - {FreightKit::Carrier#pod}
  #   - {FreightKit::Carrier#scanned_bol}
  #
  # @attribute parts
  #   @return [Array<Part>] The document's files in order, such as one image per page, for callers to merge.
  class DocumentResponse < Response
    # One file of a document, such as a page image or a PDF.
    #
    # @attribute content_type
    #   @return [String] The HTTP `Content-Type`.
    #
    # @attribute data
    #   @return [String] Raw file data.
    Part = Data.define(:content_type, :data)

    attr_writer :parts

    def parts = @parts || []
  end
end
