class PasswordResetsController < ApplicationController
  rate_limit to: 10, within: 3.minutes, only: :create, name: "ip", with: :reset_requested
  rate_limit to: 3, within: 15.minutes, only: :create, name: "email", with: :reset_requested,
    by: -> { Digest::SHA256.hexdigest(reset_email) }

  before_action :protect_reset_link, except: :create
  before_action :set_token, only: %i[edit update]

  def create
    user = User.find_by(email: reset_email)
    recovery_email(user).deliver_later if user
    reset_requested
  end

  def edit
    @user = User.find_by_token_for(:password_reset, @token)
    invalid_link unless @user
  end

  def invitation
    @user = User.joins(:account_request).merge(AccountRequest.approved)
      .find_by(perishable_token: params[:invitation_token], last_request_at: nil)
    return invalid_link unless @user

    @newly_invited_user = true
    @token = @user.generate_token_for(:password_reset)
    render :edit
  end

  def update
    saved = save_password
    return invalid_link unless @user
    return render :edit, status: :unprocessable_content unless saved

    if @first_login
      UserSession.create(@user, true)
      redirect_to upload_path, status: :see_other
    else
      current_user_session.destroy if current_user == @user
      UserNotification.password_reset_confirmation(@user).deliver_later
      redirect_to login_path, notice: "Password updated! Log in with your new password.", status: :see_other
    end
  end

  private

  def set_token
    @token = params[:token]
    invalid_link unless @token.is_a?(String) && @token.present?
  end

  def save_password
    User.transaction do
      # Check the token under lock so two submissions can't both use it.
      @user = User.lock.find_by_token_for(:password_reset, @token)
      @user = nil if @user && activation_from_bad_ip?(@user)
      next unless @user

      @first_login = @user.never_activated?
      @newly_invited_user = unclaimed_invite?(@user)
      credentials = params.expect(user: %i[password password_confirmation])
      @user.password = credentials[:password].to_s
      @user.password_confirmation = credentials[:password_confirmation]
      next unless @user.save_without_session_maintenance

      @user.clear_token! unless @user.active?
      @user.update_account_request! if @newly_invited_user
      true
    end
  end

  def recovery_email(user)
    unclaimed_invite?(user) ? InviteNotification.approved_request(user) : UserNotification.forgot_password(user)
  end

  def unclaimed_invite?(user)
    user.never_activated? && user.account_request&.approved?
  end

  # A reset activates a signup, so it refuses a banned IP like users#activate does
  def activation_from_bad_ip?(user)
    !user.active? && !unclaimed_invite?(user) && is_from_a_bad_ip?
  end

  def reset_email
    @reset_email ||= params.permit(:email)[:email].to_s.strip.downcase
  end

  def reset_requested
    redirect_to login_path, notice: "Check your email and click the link to reset your password!", status: :see_other
  end

  def invalid_link
    redirect_to login_path, error: "That link no longer works. Click “Forgot Your Password?” to get a new one.", status: :see_other
  end

  def protect_reset_link
    no_store
    response.headers["Referrer-Policy"] = "no-referrer"
  end
end
