-- XNAH Backup: part of XNAH, shipped in the same zip. It has no code of its own: it only gives Save data / Load data a
-- file of their own, WTF\Account\<account>\SavedVariables\XNAH_Backup.lua (the saved table XNAHBackupDB).
-- The game loads it only when XNAH asks (Save data or Load data, Backup.lua in XNAH), so in every other session its
-- file is left as it is on disk. Everything else is done by XNAH.
local ADDON = ...
