namespace MindPal.Api.Auth;

/// Gender and avatar rules, in one place so they can be tested.
/// Avatars 1-5 are the female set, 6-10 the male set; "unspecified" may use all.
public static class ProfileRules
{
    public static bool IsValidGender(string gender) =>
        gender is "female" or "male" or "unspecified";

    public static bool AvatarAllowed(string gender, short avatarId) => gender switch
    {
        "female" => avatarId >= 1 && avatarId <= 5,
        "male" => avatarId >= 6 && avatarId <= 10,
        _ => avatarId >= 1 && avatarId <= 10,
    };

    public static short DefaultAvatar(string gender) => gender == "male" ? (short)6 : (short)1;

    /// Keeps the current picture when the new gender may use it.
    public static short AvatarAfterGenderChange(string newGender, short current) =>
        AvatarAllowed(newGender, current) ? current : DefaultAvatar(newGender);
}
