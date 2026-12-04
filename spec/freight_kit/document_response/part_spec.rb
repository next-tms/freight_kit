require 'spec_helper'

describe FreightKit::DocumentResponse::Part do
  subject(:part) { described_class.new(content_type: 'image/png', data: 'PNG') }

  let(:pdf) { "%PDF-1.4\n" }

  it { expect(part).to(eq(described_class.new(content_type: 'image/png', data: 'PNG'))) }
  it { expect(part).to(have_attributes(content_type: 'image/png', data: 'PNG', data_base64: 'UE5H')) }
  it { expect { described_class.new(content_type: 'image/png') }.to(raise_error(ArgumentError)) }

  context 'with Base64' do
    subject(:part) { described_class.new(data_base64: "JVBERi0x\nLjQK") }

    it { expect(part).to(eq(described_class.new(data: pdf))) }
    it { expect(part).to(have_attributes(content_type: 'application/pdf', data: pdf, data_base64: 'JVBERi0xLjQK')) }
  end

  context 'with unknown data' do
    subject(:part) { described_class.new(data: 'text') }

    it { expect(part.content_type).to(be_nil) }
  end

  context 'without a content type' do
    subject(:part) { described_class.new(data: pdf) }

    it { expect(part.content_type).to(eq('application/pdf')) }
  end
end
