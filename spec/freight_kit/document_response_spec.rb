require 'spec_helper'

describe FreightKit::DocumentResponse do
  let(:image) { described_class::Part.new(content_type: 'image/png', data: 'PNG') }
  let(:pdf) { described_class::Part.new(content_type: 'application/pdf', data: '%PDF') }

  describe '#content_type' do
    it { expect(described_class.new(content_type: 'image/png', parts: [pdf]).content_type).to(eq('image/png')) }
    it { expect(described_class.new(parts: [pdf, image]).content_type).to(eq('application/pdf')) }
    it { expect(described_class.new.content_type).to(be_nil) }
  end

  describe '#data' do
    it { expect(described_class.new(data: 'PNG', parts: [pdf]).data).to(eq('PNG')) }
    it { expect(described_class.new(parts: [pdf, image]).data).to(eq('%PDF')) }
    it { expect(described_class.new.data).to(be_nil) }
  end

  describe '#parts' do
    it { expect(described_class.new(content_type: 'image/png', data: 'PNG').parts).to(eq([image])) }
    it { expect(described_class.new(parts: [pdf, image]).parts).to(eq([pdf, image])) }
    it { expect(described_class.new.parts).to(eq([])) }
    it { expect(FreightKit::InvoiceResponse.new(content_type: 'application/pdf', data: '%PDF').parts).to(eq([pdf])) }
  end
end
