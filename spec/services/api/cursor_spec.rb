require "rails_helper"

RSpec.describe Api::Cursor do
  describe "round-trip" do
    it "encodes and decodes an array of scalars" do
      cursor = described_class.encode([ "2026-06-12T10:00:00.000000Z", 42 ])
      expect(described_class.decode(cursor)).to eq([ "2026-06-12T10:00:00.000000Z", 42 ])
    end

    it "encodes a single-element tuple" do
      expect(described_class.decode(described_class.encode([ 7 ]))).to eq([ 7 ])
    end
  end

  describe "opacity" do
    it "does not expose the raw id (the cursor is not the id verbatim)" do
      cursor = described_class.encode([ 12345 ])
      expect(cursor).not_to include("12345")
    end

    it "produces a URL-safe, unpadded string" do
      cursor = described_class.encode([ "a/b+c", 999 ])
      expect(cursor).to match(/\A[A-Za-z0-9_-]+\z/)
    end
  end

  describe "decode validation" do
    it "raises InvalidCursor on malformed Base64" do
      expect { described_class.decode("!!!not base64!!!") }.to raise_error(described_class::InvalidCursor)
    end

    it "raises InvalidCursor when the payload is not an array" do
      blob = Base64.urlsafe_encode64('{"id":1}', padding: false)
      expect { described_class.decode(blob) }.to raise_error(described_class::InvalidCursor)
    end

    it "raises InvalidCursor on an arity mismatch" do
      cursor = described_class.encode([ 1 ])
      expect { described_class.decode(cursor, arity: 2) }.to raise_error(described_class::InvalidCursor)
    end

    it "raises InvalidCursor on a blank/garbage string" do
      expect { described_class.decode("") }.to raise_error(described_class::InvalidCursor)
    end

    it "raises an ArgumentError (so controller Integer()/Time coercion funnels alike)" do
      expect(described_class::InvalidCursor.ancestors).to include(ArgumentError)
    end
  end
end
