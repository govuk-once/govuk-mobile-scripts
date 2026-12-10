FROM ruby:4.0.10

# For zScaler...
ADD https://raw.githubusercontent.com/alphagov/govuk-infrastructure/refs/heads/main/cacerts/zscaler-root-ca.pem /usr/local/share/ca-certificates/zscaler.pem
ENV SSL_CERT_FILE="/usr/local/share/ca-certificates/zscaler.pem"
ENV REQUESTS_CA_BUNDLE="/usr/local/share/ca-certificates/zscaler.pem"

COPY .ruby-version /code/
COPY Gemfile* /code/
WORKDIR /code
RUN bundle install

COPY . /code/
