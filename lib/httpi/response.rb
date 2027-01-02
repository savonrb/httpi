require "zlib"
require "stringio"
require "rack/utils"

require "httpi/dime"
require "httpi/cookie"

module HTTPI
  # = HTTPI::Response
  #
  # Represents an HTTP response and contains various response details.
  class Response
    # Range of HTTP response codes considered to be successful.
    SuccessfulResponseCodes = 200..299
    # HTTP response codes considered to be a redirect.
    RedirectResponseCodes = [301, 302, 303, 307, 308]

    # Initializer expects an HTTP response +code+, +headers+ and +body+.
    def initialize(code, headers, body)
      self.code = code.to_i
      self.headers = HTTPI::Utils::Headers.new.merge(headers)
      self.raw_body = body
    end

    attr_accessor :code, :headers, :raw_body
    attr_writer :attachments

    # Returns whether the HTTP response is considered successful.
    def error?
      !SuccessfulResponseCodes.include? code.to_i
    end

    # Returns whether the HTTP response is a multipart response.
    def multipart?
      !!(headers["Content-Type"] =~ /^multipart/i)
    end

    # Returns a list of cookies from the response.
    def cookies
      @cookies ||= Cookie.list_from_headers(headers)
    end

    # Returns any DIME attachments.
    def attachments
      @body ||= nil
      decode_body unless @body
      @attachments ||= []
    end

    # Returns the HTTP response body.
    def body
      @body ||= nil
      decode_body unless @body
      @body
    end

    attr_writer :body

    private

    def decode_body
      return @body = "" if !raw_body || raw_body.empty?

      body = if gzipped_response?
        decoded_gzip_body
      elsif deflated_response?
        decoded_deflate_body
      else
        raw_body
      end
      @body = dime_response? ? decoded_dime_body(body) : body
    end

    # Returns whether the response is gzipped.
    def gzipped_response?
      headers["Content-Encoding"] == "gzip"
    end

    # Returns whether the response is deflated.
    def deflated_response?
      headers["Content-Encoding"] == "deflate"
    end

    # Returns whether this is a DIME response.
    def dime_response?
      headers["Content-Type"] == "application/dime"
    end

    # Returns the gzip decoded response body.
    def decoded_gzip_body
      unless (gzip = Zlib::GzipReader.new(StringIO.new(raw_body)))
        raise ArgumentError, "Unable to create Zlib::GzipReader"
      end
      gzip.read
    ensure
      gzip&.close
    end

    # Returns the inflated response body. Some servers send raw deflate data
    # without the zlib header that RFC 9110 requires, so this accepts both.
    def decoded_deflate_body
      body = begin
        Zlib::Inflate.inflate(raw_body)
      rescue Zlib::DataError
        inflate_raw_data
      end
      # Zlib::GzipReader returns the same encoding.
      body.force_encoding(Encoding.default_external)
    end

    def inflate_raw_data
      inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS)
      # JRuby may need an extra byte to see the end of raw data.
      body = inflater.inflate((RUBY_ENGINE == "jruby") ? raw_body + "\0" : raw_body)
      # Returns the rest of the body, or raises if the data is incomplete.
      body << inflater.finish unless inflater.finished?
      body
    ensure
      inflater&.close
    end

    # Returns the DIME decoded response body.
    def decoded_dime_body(body = nil)
      dime = Dime.new(body || raw_body)
      self.attachments = dime.binary_records
      dime.xml_records.first.data
    end
  end
end
