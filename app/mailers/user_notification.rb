class UserNotification < ApplicationMailer
  def forgot_password(user)
    @url = edit_password_reset_url(token: user.generate_token_for(:password_reset))
    mail to: user.email, subject: "[#{hostname}] Change your password"
  end

  def password_reset_confirmation(user)
    mail to: user.email, subject: "[#{hostname}] Your password was reset"
  end

  def signup(user)
    @user = user
    set_activation_url
    mail to: user.email, subject: "[#{hostname}] Welcome!"
  end

  def activation(user)
    @url = "https://#{hostname}/#{user.login}"
    mail to: user.email, subject: "[#{hostname}] Your account has been activated!"
  end

  # The user gets 30 days; the purge waits 60, so a late request or a problem can still be fixed
  def account_deleted(user)
    @user = user
    mail to: user.email, subject: "[#{hostname}] Your account is deleted"
  end

  protected

  def set_activation_url
    @url = "https://#{hostname}/activate/#{@user.perishable_token}"
  end
end
