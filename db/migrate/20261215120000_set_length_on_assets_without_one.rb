class SetLengthOnAssetsWithoutOne < ActiveRecord::Migration[8.1]
  # 20 uploads from 2011 to 2013 have no readable length, and a play of one raises without it
  def up
    execute "UPDATE assets SET length = 180 WHERE length IS NULL"
  end

  def down; end
end
