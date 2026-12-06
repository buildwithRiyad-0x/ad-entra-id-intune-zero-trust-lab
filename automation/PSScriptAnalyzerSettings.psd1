@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Interactive lab scripts: colored console output is intentional
        'PSAvoidUsingWriteHost'
        # Helper functions inside scripts are internal; ShouldProcess is implemented at script level
        'PSUseShouldProcessForStateChangingFunctions'
        # Lab scripts display generated secrets once, on purpose (documented)
        'PSAvoidUsingPlainTextForPassword'
    )
}
