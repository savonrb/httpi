require "spec_helper"
require "integration/support/server"

describe HTTPI::Adapter::EmHttpRequest do
  if EM_HTTP_AVAILABLE
    subject(:adapter) { :em_http }

    around :each do |example|
      EM.synchrony do
        example.run
        EM.stop
      end
    end

    context "http requests" do
      before :all do
        # for some reason, these specs don't work with "localhost". [dh, 2012-12-15]
        @server = IntegrationServer.run(host: "127.0.0.1")
      end

      after :all do
        @server.stop
      end

      it "sends and receives HTTP headers" do
        request = HTTPI::Request.new(@server.url + "x-header")
        request.headers["X-Header"] = "HTTPI"

        response = HTTPI.get(request, adapter)
        expect(response.body).to include("HTTPI")
      end

      it "it supports headers with multiple values" do
        request = HTTPI::Request.new(@server.url + "cookies")

        response = HTTPI.get(request, adapter)
        cookies = ["cookie1=chip1; path=/", "cookie2=chip2; path=/"]
        expect(response.headers["Set-Cookie"]).to eq(cookies)
      end

      if RUBY_PLATFORM.match?(/java/)
        pending <<-MSG
          It seems like JRuby is missing support for inactivity timeout! See related issues on GitHub:
            - https://github.com/eventmachine/eventmachine/issues/155
            - https://github.com/eventmachine/eventmachine/pull/312
        MSG
      else
        it "it supports read timeout" do
          request = HTTPI::Request.new(@server.url + "timeout")
          request.read_timeout = 0.5 # seconds

          expect do
            HTTPI.get(request, adapter)
          end.to raise_exception(HTTPI::TimeoutError)
        end
      end

      %w[gzip deflate].each do |encoding|
        it "decodes #{encoding} responses" do
          request = HTTPI::Request.new(@server.url + encoding)
          request.gzip

          response = HTTPI.get(request, adapter)
          expect(response.body).to eq("compressed")
        end
      end

      it "executes GET requests" do
        response = HTTPI.get(@server.url, adapter)
        expect(response.body).to eq("get")
        expect(response.headers["Content-Type"]).to eq("text/plain")
      end

      it "executes POST requests" do
        response = HTTPI.post(@server.url, "<some>xml</some>", adapter)
        expect(response.body).to eq("post")
        expect(response.headers["Content-Type"]).to eq("text/plain")
      end

      it "executes HEAD requests" do
        response = HTTPI.head(@server.url, adapter)
        expect(response.code).to eq(200)
        expect(response.headers["Content-Type"]).to eq("text/plain")
      end

      it "executes PUT requests" do
        response = HTTPI.put(@server.url, "<some>xml</some>", adapter)
        expect(response.body).to eq("put")
        expect(response.headers["Content-Type"]).to eq("text/plain")
      end

      it "executes DELETE requests" do
        response = HTTPI.delete(@server.url, adapter)
        expect(response.body).to eq("delete")
        expect(response.headers["Content-Type"]).to eq("text/plain")
      end

      it "supports basic authentication" do
        request = HTTPI::Request.new(@server.url + "basic-auth")
        request.auth.basic("admin", "secret")

        response = HTTPI.get(request, adapter)
        expect(response.body).to eq("basic-auth")
      end

      # it does not support digest authentication

      # it does not support chunked response
    end

    # it does not support ssl authentication

    context "https requests" do
      before :all do
        @server = IntegrationServer.run(host: "127.0.0.1", ssl: true)
      end

      after :all do
        @server.stop
      end

      it "refuses the request because it cannot verify the certificate" do
        request = HTTPI::Request.new(@server.url)

        expect { HTTPI.get(request, adapter) }
          .to raise_error(HTTPI::NotSupportedError, /cannot verify TLS certificates/)
      end

      it "sends the request unverified when verify_mode is :none" do
        request = HTTPI::Request.new(@server.url)
        request.auth.ssl.verify_mode = :none

        response = HTTPI.get(request, adapter)
        expect(response.body).to eq("get")
      end
    end
  end
end
