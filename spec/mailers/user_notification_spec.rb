require "rails_helper"

RSpec.describe UserNotification, type: :mailer do
  describe "account_deleted" do
    let(:user) { users(:arthur) }
    let(:mail) { described_class.account_deleted(user) }

    it "goes to the user" do
      expect(mail.to).to eq([user.email])
      expect(mail.from).to eq([Rails.configuration.alonetone.email.to_s])
      expect(mail.subject).to eq("[#{Rails.configuration.alonetone.hostname}] Your account is deleted")
    end

    it "says the user has 30 days to ask for a restore by email" do
      expect(mail.body).to include(user.login)
      expect(mail.body).to include("You have 30 days")
      expect(mail.body).to include("support@alonetone.com")
    end
  end
end
