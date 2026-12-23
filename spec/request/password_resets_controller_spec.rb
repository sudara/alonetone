require "rails_helper"

RSpec.describe PasswordResetsController, type: :request do
  let(:user) { users(:arthur) }
  let(:passwords) { { password: "my new password", password_confirmation: "my new password" } }

  def request_reset(email = user.email)
    perform_enqueued_jobs do
      post "/password_resets", params: { email: email }
    end
  end

  def emailed_link
    URI(last_email.body.decoded[%r{https?://\S+/password_resets/\S+}]).request_uri
  end

  def open_reset
    request_reset
    get emailed_link
    expect(response).to be_successful
    response.parsed_body.at_css('input[name="token"]')["value"]
  end

  def submit_reset(token, attributes = passwords)
    put "/password_resets", params: { token: token, user: attributes }
  end

  it "keeps the existing password usable when the reset email is ignored" do
    request_reset
    post "/user_sessions", params: { user_session: { login: user.login, password: "test" } }

    expect(response).to redirect_to('/arthur')
    expect(session[:user_credentials]).to eq(user.reload.persistence_token)
  end

  it "sends the link asynchronously without changing the user or signing anyone in" do
    expect {
      post "/password_resets", params: { email: user.email }
    }.not_to change { user.reload.attributes }

    expect(session[:user_credentials]).to be_nil
    expect {
      perform_enqueued_jobs
    }.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(last_email.to).to eq([user.email])
    expect(last_email.body.decoded).to include("expires in 15 minutes", "Your password hasn't changed.")
    get emailed_link
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Almost back in, just pick a new password")
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
  end

  it "returns the same response for unknown and deleted accounts without sending email" do
    request_reset
    expect(response).to redirect_to(login_path)
    notice = flash[:notice]
    expect(notice).to be_present

    user.soft_delete
    [user.email, "unknown@example.com"].each do |email|
      expect {
        request_reset(email)
      }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response).to redirect_to(login_path)
      expect(flash[:notice]).to eq(notice)
      expect(flash[:error]).to be_nil
    end
  end

  it "sends an unclaimed invitation again" do
    invitee = users(:newly_approved)

    expect { request_reset(invitee.email) }.not_to change { invitee.reload.attributes }

    expect(response).to redirect_to(login_path)
    expect(last_email.to).to eq([invitee.email])
    expect(emailed_link).to eq("/password_resets/#{invitee.perishable_token}/edit")
  end

  it "lets a signup that never activated pick a new password, which activates the account" do
    signup = users(:not_activated)
    request_reset(signup.email)
    expect(last_email.to).to eq([signup.email])
    get emailed_link
    token = response.parsed_body.at_css('input[name="token"]')["value"]

    submit_reset(token)

    expect(response).to redirect_to(upload_path)
    expect(signup.reload).to be_active
    expect(signup.valid_password?(passwords[:password])).to be(true)
    expect(session[:user_credentials]).to eq(signup.persistence_token)
  end

  it "does not activate a signup from a banned IP" do
    signup = users(:not_activated)
    request_reset(signup.email)
    get emailed_link
    token = response.parsed_body.at_css('input[name="token"]')["value"]
    BannedIp.create!(ip: '127.0.0.1')

    expect { submit_reset(token) }.not_to change { signup.reload.attributes }
    expect(response).to redirect_to(login_path)
  end

  it "lets an account log in again after a reset when an old reset request left it locked" do
    user.update_columns(perishable_token: "old_reset", last_request_at: 1.day.ago)
    token = open_reset

    submit_reset(token)

    expect(response).to redirect_to(login_path)
    post "/user_sessions", params: { user_session: { login: user.login, password: passwords[:password] } }
    expect(session[:user_credentials]).to eq(user.reload.persistence_token)
  end

  it "keeps the reset wording when a signup that never activated mistypes the confirmation" do
    request_reset(users(:not_activated).email)
    get emailed_link
    token = response.parsed_body.at_css('input[name="token"]')["value"]

    submit_reset(token, passwords.merge(password_confirmation: "does not match"))

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Almost back in, just pick a new password")
  end

  it "limits repeated requests to the same address across IPs without disclosing the limit" do
    store = ActiveSupport::Cache::MemoryStore.new
    allow(described_class.cache_store).to receive(:increment).and_wrap_original do |_, key, amount, **options|
      store.increment(key, amount, **options)
    end

    expect {
      4.times do |i|
        email = i.even? ? user.email : " #{user.email.upcase} "
        post "/password_resets", params: { email: email }, headers: { "REMOTE_ADDR" => "192.0.2.#{i}" }
        expect(response).to redirect_to(login_path)
        expect(flash[:notice]).to be_present
      end
      perform_enqueued_jobs
    }.to change { ActionMailer::Base.deliveries.size }.by(3)
  end

  it "expires the link on both the form and submission after 15 minutes" do
    token = open_reset
    link = emailed_link

    travel 16.minutes do
      get link
      expect(response).to redirect_to(login_path)
      expect(flash[:error]).to include("Forgot Your Password?")
      expect { submit_reset(token) }.not_to change { user.reload.crypted_password }
      expect(response).to redirect_to(login_path)
    end
  end

  it "rejects a modified token" do
    token = open_reset
    expect { submit_reset("#{token}x") }.not_to change { user.reload.crypted_password }
    expect(response).to redirect_to(login_path)
  end

  it "rejects missing and malformed tokens" do
    [nil, ["not a token"]].each do |token|
      get "/password_resets/edit", params: { token: token }
      expect(response).to redirect_to(login_path)
      submit_reset(token)
      expect(response).to redirect_to(login_path)
    end
  end

  it "requires a new password as well as a matching confirmation" do
    token = open_reset
    submit_reset(token, passwords.except(:password))
    expect(response).to have_http_status(:unprocessable_content)
    expect(user.reload.valid_password?("test")).to be(true)
  end

  it "does not reset an account deleted after requesting a link" do
    token = open_reset
    user.soft_delete
    expect { submit_reset(token) }.not_to change { user.reload.crypted_password }
    expect(response).to redirect_to(login_path)
  end

  it "invalidates the link when the email changes" do
    token = open_reset
    user.update!(email: "new@example.com")
    expect { submit_reset(token) }.not_to change { user.reload.crypted_password }
    expect(response).to redirect_to(login_path)
  end

  it "changes the password, invalidates previous sessions and requires a fresh login" do
    post "/user_sessions", params: { user_session: { login: user.login, password: "test" } }
    token = open_reset
    expect { submit_reset(token) }.to change { user.reload.persistence_token }
    expect(response).to redirect_to(login_path)
    expect(flash[:notice]).to eq("Password updated! Log in with your new password.")
    expect(session[:user_credentials]).to be_nil
    expect(user.valid_password?("test")).to be(false)

    post "/user_sessions", params: { user_session: { login: user.login, password: passwords[:password] } }
    expect(session[:user_credentials]).to eq(user.reload.persistence_token)
  end

  it "emails the account owner only after a successful reset" do
    token = open_reset
    expect {
      perform_enqueued_jobs { submit_reset(token, passwords.merge(password_confirmation: "mismatch")) }
    }.not_to change { ActionMailer::Base.deliveries.size }
    expect {
      perform_enqueued_jobs { submit_reset(token) }
    }.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(last_email.to).to eq([user.email])
    expect(last_email.subject).to include("Your password was reset")
    expect(last_email.body.decoded).to include("If you didn't do this", "support@alonetone.com")
    expect(last_email.body.decoded).not_to include(token)
    expect(last_email.body.decoded).not_to include(passwords[:password])
  end

  it "invalidates all outstanding links once a password has been set" do
    first = open_reset
    travel 1.minute
    second = open_reset
    submit_reset(second)
    expect(user.reload.valid_password?(passwords[:password])).to be(true)

    [first, second].each do |token|
      expect { submit_reset(token) }.not_to change { user.reload.crypted_password }
      expect(response).to redirect_to(login_path)
      expect(flash[:error]).to be_present
    end
  end

  it "lets the user retry a mismatched confirmation without consuming the link" do
    token = open_reset
    submit_reset(token, passwords.merge(password_confirmation: "does not match"))
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('Almost back in, just pick a new password')
    expect(response.parsed_body.at_css('input[name="token"]')["value"]).to eq(token)
    expect(session[:user_credentials]).to be_nil
    submit_reset(token)
    expect(user.reload.valid_password?(passwords[:password])).to be(true)
  end

  it "does not accept an activation token or a legacy reset token as an invitation" do
    user.reset_perishable_token!
    [user, users(:not_activated)].each do |account|
      get "/password_resets/#{account.perishable_token}/edit"
      expect(response).to redirect_to(login_path)
      expect { submit_reset(account.perishable_token) }.not_to change { account.reload.crypted_password }
    end
  end

  it "keeps approved invitations usable and claims them only once" do
    invitee = users(:newly_approved)
    InviteNotification.approved_request(invitee).deliver_now
    link = emailed_link
    expect(link).to eq("/password_resets/#{invitee.perishable_token}/edit")
    get link
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Pick a password and you can start uploading!")
    expect {
      perform_enqueued_jobs { submit_reset(response.parsed_body.at_css('input[name="token"]')["value"]) }
    }.not_to change { ActionMailer::Base.deliveries.size }

    expect(response).to redirect_to(upload_path)
    expect(invitee.reload).to be_active
    expect(invitee.account_request).to be_claimed
    expect(session[:user_credentials]).to eq(invitee.persistence_token)
    get link
    expect(response).to redirect_to(login_path)
  end
end
