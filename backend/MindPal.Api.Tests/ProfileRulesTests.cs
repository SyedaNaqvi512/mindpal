using MindPal.Api.Auth;

namespace MindPal.Api.Tests;

public class ProfileRulesTests
{
    [Theory]
    [InlineData("female", true)]
    [InlineData("male", true)]
    [InlineData("unspecified", true)]
    [InlineData("other", false)]
    [InlineData("", false)]
    public void Only_the_three_genders_are_valid(string gender, bool ok) =>
        Assert.Equal(ok, ProfileRules.IsValidGender(gender));

    [Theory]
    [InlineData("female", 1, true)]
    [InlineData("female", 5, true)]
    [InlineData("female", 6, false)]
    [InlineData("male", 6, true)]
    [InlineData("male", 5, false)]
    [InlineData("unspecified", 1, true)]
    [InlineData("unspecified", 10, true)]
    [InlineData("unspecified", 11, false)]
    [InlineData("unspecified", 0, false)]
    public void Avatar_sets_follow_gender(string gender, short id, bool ok) =>
        Assert.Equal(ok, ProfileRules.AvatarAllowed(gender, id));

    [Fact]
    public void Changing_to_a_gender_that_can_use_the_picture_keeps_it() =>
        Assert.Equal((short)3, ProfileRules.AvatarAfterGenderChange("unspecified", 3));

    [Fact]
    public void Changing_female_to_male_gives_the_default_male_picture() =>
        Assert.Equal((short)6, ProfileRules.AvatarAfterGenderChange("male", 3));

    [Fact]
    public void Changing_male_to_female_gives_the_default_female_picture() =>
        Assert.Equal((short)1, ProfileRules.AvatarAfterGenderChange("female", 8));
}
